// infomap_cluster.cpp
//
// Faithful port of `GYFaceClusterManager.firstClusterEmbeddings` from the
// reference project `GYFaceImageCluster` (FaceCluster). All order-sensitive
// operations run here in C++ so the result matches the reference project.
//
// Pipeline (identical to the reference):
//   1. L2-normalize every embedding row.
//   2. Lexicographically reorder rows; remember the mapping (newIndex -> originalIndex).
//   3. Build a DIRECTED KNN graph: for each i, keep the top-K neighbours j>i whose
//      cosine similarity >= edgeThreshold. (K = min(numFaces*0.01 + 5, 100).)
//   4. InfoMap community detection (directed, two-level).
//   5. Isolated nodes become their own single-node clusters.
//   6. Average-linkage HAC on community centroids (unnormalized mean used for the
//      centroid dot product, exactly as the reference).
//   7. Drop clusters smaller than minClusterSize; sort by size descending; order
//      each cluster by squared distance to its centroid; remap to original indices.

#include "infomap_cluster.h"

#include <vector>
#include <map>
#include <set>
#include <unordered_map>
#include <algorithm>
#include <cmath>
#include <numeric>
#include <cstring>
#include <cstdlib>
#include <utility>

#include "Infomap.h"

namespace {

float dot(const float* a, const float* b, int dims) {
    float s = 0.0f;
    for (int i = 0; i < dims; ++i) s += a[i] * b[i];
    return s;
}

void normalizeInPlace(float* v, int dims) {
    float norm = 0.0f;
    for (int i = 0; i < dims; ++i) norm += v[i] * v[i];
    norm = std::sqrt(norm);
    if (norm > 0.0f) {
        float inv = 1.0f / norm;
        for (int i = 0; i < dims; ++i) v[i] *= inv;
    }
}

void sortTopKPairs(std::vector<std::pair<float, int>>& similarities, int k) {
    if (k >= static_cast<int>(similarities.size())) return;
    std::partial_sort(similarities.begin(), similarities.begin() + k, similarities.end(),
                      [](const std::pair<float, int>& a, const std::pair<float, int>& b) {
        return a.first > b.first;
    });
}

bool compareDescendingSize(const std::vector<unsigned int>& a,
                           const std::vector<unsigned int>& b) {
    return a.size() > b.size();
}

float squaredEuclideanDistance(const float* a, const float* b, int dims) {
    float result = 0.0f;
    for (int i = 0; i < dims; ++i) {
        float d = a[i] - b[i];
        result += d * d;
    }
    return result;
}

void sortClustersBySquaredDistance(std::vector<std::vector<unsigned int>>& retClusters,
                                   const float* data, int dims) {
    for (auto& cluster : retClusters) {
        std::vector<float> center(dims, 0.0f);
        for (unsigned int index : cluster) {
            const float* feature = data + index * dims;
            for (int d = 0; d < dims; ++d) center[d] += feature[d];
        }
        float scale = 1.0f / static_cast<float>(cluster.size());
        for (int d = 0; d < dims; ++d) center[d] *= scale;

        std::sort(cluster.begin(), cluster.end(), [&](unsigned int a, unsigned int b) {
            const float* fa = data + a * dims;
            const float* fb = data + b * dims;
            return squaredEuclideanDistance(fa, center.data(), dims)
                 < squaredEuclideanDistance(fb, center.data(), dims);
        });
    }
}

struct ClusterNode {
    int cluster_id;
    int origin_id;
    int avg_age;
    ClusterNode(int idx, int age) : cluster_id(idx), origin_id(idx), avg_age(age) {}
};

struct Cluster {
    int cid;
    int avg_age;
    std::vector<int> member_indices;
    bool active = true;
};

float average_linkage_cosine(const Cluster& c1, const Cluster& c2,
                             const std::vector<float>& simMatrix, int N, float top_percent) {
    float sim = 0;
    if (top_percent >= 1.f) {
        float sum = 0.0f;
        int count = 0;
        for (int idx1 : c1.member_indices) {
            for (int idx2 : c2.member_indices) {
                sum += simMatrix[idx1 * N + idx2];
                ++count;
            }
        }
        sim = sum / count;
    } else {
        std::vector<float> sims;
        sims.reserve(c1.member_indices.size() * c2.member_indices.size());
        for (int idx1 : c1.member_indices) {
            for (int idx2 : c2.member_indices) {
                sims.push_back(simMatrix[idx1 * N + idx2]);
            }
        }
        int total = static_cast<int>(sims.size());
        int top_k = std::max(1, static_cast<int>(total * top_percent + 0.5f));
        std::nth_element(sims.begin(), sims.end() - top_k, sims.end());
        float sum = 0.0f;
        for (auto it = sims.end() - top_k; it != sims.end(); ++it) sum += *it;
        sim = sum / top_k;
    }

    float minValue = static_cast<float>(std::min(c1.member_indices.size(), c2.member_indices.size()));
    float scale = std::min(1.0f + 0.2f * std::log10(minValue), 1.25f);

    if (c1.avg_age < 18 && c2.avg_age < 18) {
        scale *= 0.95f;
    }
    return sim * scale;
}

std::vector<std::vector<ClusterNode*>> hac_merge_cosine(
    std::vector<ClusterNode>& nodes, float sim_threshold, float mergeFace_threshold,
    const std::vector<float>& simMatrix, int N, float top_percent,
    std::vector<std::vector<int>>& closeNodes,
    std::unordered_map<unsigned int, std::vector<unsigned int>>& rets) {
    int n = static_cast<int>(nodes.size());
    std::vector<Cluster> clusters(n);
    for (int i = 0; i < n; ++i) {
        clusters[i].member_indices = {i};
        clusters[i].active = true;
        clusters[i].cid = i;
        clusters[i].avg_age = nodes[i].avg_age;
        nodes[i].cluster_id = i;
    }
    int max_cid = n;

    int CACHE_N = std::min(20000, N);
    auto* sim_cache = static_cast<float*>(std::malloc(static_cast<size_t>(CACHE_N) * CACHE_N * sizeof(float)));
    std::memset(sim_cache, 0, static_cast<size_t>(CACHE_N) * CACHE_N * sizeof(float));
    for (int i = 0; i < n && i < CACHE_N; ++i) {
        for (int j = i + 1; j < n && j < CACHE_N; ++j) {
            float s = average_linkage_cosine(clusters[i], clusters[j], simMatrix, N, top_percent);
            sim_cache[i * CACHE_N + j] = s;
        }
    }

    while (true) {
        float max_sim = -std::numeric_limits<float>::max();
        int idx_a = -1, idx_b = -1;

        for (int i = 0; i < static_cast<int>(clusters.size()); ++i) {
            if (!clusters[i].active) continue;
            for (int j = i + 1; j < static_cast<int>(clusters.size()); ++j) {
                if (!clusters[j].active) continue;

                float sim = 0;
                int id_a = clusters[i].cid, id_b = clusters[j].cid;
                bool cache_enabled = id_a < CACHE_N && id_b < CACHE_N;
                if (cache_enabled) {
                    sim = sim_cache[id_a * CACHE_N + id_b];
                }
                if (sim == 0) {
                    sim = average_linkage_cosine(clusters[i], clusters[j], simMatrix, N, top_percent);
                    if (cache_enabled) {
                        sim_cache[id_a * CACHE_N + id_b] = sim;
                    }
                }

                if (sim > max_sim) {
                    max_sim = sim;
                    idx_a = i;
                    idx_b = j;
                }
            }
        }

        if (max_sim < sim_threshold || idx_a == -1 || idx_b == -1) break;

        auto avgAge = (clusters[idx_a].avg_age * static_cast<int>(clusters[idx_a].member_indices.size())
                    + clusters[idx_b].avg_age * static_cast<int>(clusters[idx_b].member_indices.size()))
                    / (static_cast<int>(clusters[idx_a].member_indices.size())
                       + static_cast<int>(clusters[idx_b].member_indices.size()));
        clusters[idx_a].member_indices.insert(clusters[idx_a].member_indices.end(),
                                              clusters[idx_b].member_indices.begin(),
                                              clusters[idx_b].member_indices.end());
        clusters[idx_a].cid = max_cid++;
        clusters[idx_a].avg_age = avgAge;

        for (int idx : clusters[idx_b].member_indices) {
            nodes[idx].cluster_id = nodes[clusters[idx_a].member_indices[0]].cluster_id;
        }
        clusters[idx_b].active = false;
    }

    std::vector<std::vector<ClusterNode*>> clusters_result;
    for (const auto& cluster : clusters) {
        if (!cluster.active) continue;
        std::vector<ClusterNode*> group;
        for (int idx : cluster.member_indices) {
            group.push_back(&nodes[idx]);
        }
        clusters_result.push_back(std::move(group));
    }

    if (mergeFace_threshold > 0) {
        std::vector<Cluster> new_clusters;
        for (int i = 0; i < static_cast<int>(clusters.size()); ++i) {
            if (!clusters[i].active) continue;
            std::vector<unsigned int> ids;
            for (int idx : clusters[i].member_indices) {
                auto& r = rets[nodes[idx].origin_id];
                ids.insert(ids.end(), r.begin(), r.end());
            }
            if (ids.size() < 5) continue;
            new_clusters.push_back(clusters[i]);
        }

        for (int i = 0; i < static_cast<int>(new_clusters.size()); ++i) {
            for (int j = i + 1; j < static_cast<int>(new_clusters.size()); ++j) {
                float sim = 0;
                int id_a = new_clusters[i].cid, id_b = new_clusters[j].cid;
                bool cache_enabled = id_a < CACHE_N && id_b < CACHE_N;
                if (cache_enabled) {
                    sim = sim_cache[id_a * CACHE_N + id_b];
                }
                if (sim == 0) {
                    sim = average_linkage_cosine(new_clusters[i], new_clusters[j], simMatrix, N, top_percent);
                    if (cache_enabled) {
                        sim_cache[id_a * CACHE_N + id_b] = sim;
                    }
                }
                if (sim >= sim_threshold - mergeFace_threshold && sim < sim_threshold) {
                    closeNodes.push_back({i, j});
                }
            }
        }
    }

    std::free(sim_cache);
    return clusters_result;
}

void inplace_sort_embeddings(float* data, int numSamples, int dims, std::vector<int>& indices) {
    indices.resize(numSamples);
    for (int i = 0; i < numSamples; ++i) indices[i] = i;

    auto cmp = [&](int a, int b) {
        const float* pa = data + a * dims;
        const float* pb = data + b * dims;
        for (int i = 0; i < dims; ++i) {
            if (pa[i] < pb[i]) return true;
            if (pa[i] > pb[i]) return false;
        }
        return false;
    };

    std::sort(indices.begin(), indices.end(), cmp);

    std::vector<bool> visited(numSamples, false);
    std::vector<float> temp(dims);

    for (int i = 0; i < numSamples; ++i) {
        if (visited[i] || indices[i] == i) continue;
        int j = i;
        std::memcpy(temp.data(), data + j * dims, sizeof(float) * dims);
        while (!visited[j]) {
            visited[j] = true;
            int next = indices[j];
            if (next == i) {
                std::memcpy(data + j * dims, temp.data(), sizeof(float) * dims);
                break;
            }
            std::memcpy(data + j * dims, data + next * dims, sizeof(float) * dims);
            j = next;
        }
    }
}

} // namespace

extern "C" int infomap_cluster_faces(const float* embeddings,
                                     const int* ages,
                                     int numFaces,
                                     int dims,
                                     double edgeThreshold,
                                     double hacThreshold,
                                     double hacPercent,
                                     int minClusterSize,
                                     float topKScale,
                                     int topKBase,
                                     int topKCap,
                                     int* clusterOfFace) {
    // Initialize output: -1 means "not in any kept cluster".
    for (int i = 0; i < numFaces; ++i) clusterOfFace[i] = -1;
    if (numFaces <= 0 || dims <= 0) return 0;

    const float threshold = static_cast<float>(edgeThreshold);
    const int K = std::min(static_cast<int>(numFaces * topKScale + topKBase), topKCap);
    const float hac_sim_threshold = static_cast<float>(hacThreshold);
    const float faceMergeThreshold = 0.0f; // closeNodes not used by PhotoManager
    const float hac_percent = static_cast<float>(hacPercent);
    const int minClusterNum = minClusterSize;

    // 1. L2-normalize every embedding row.
    std::vector<float> data(static_cast<size_t>(numFaces) * dims);
    std::memcpy(data.data(), embeddings, static_cast<size_t>(numFaces) * dims * sizeof(float));
    for (int i = 0; i < numFaces; ++i) {
        normalizeInPlace(data.data() + i * dims, dims);
    }

    // 2. Lexicographic reorder.
    std::vector<int> dataIndices;
    inplace_sort_embeddings(data.data(), numFaces, dims, dataIndices);

    // 3. Build a DIRECTED KNN graph (j > i only).
    std::vector<std::pair<int, int>> edges;
    std::vector<float> weights;
    for (int i = 0; i < numFaces; ++i) {
        const float* vi = data.data() + i * dims;
        std::vector<std::pair<float, int>> similarities;
        for (int j = i + 1; j < numFaces; ++j) {
            float sim = dot(vi, data.data() + j * dims, dims);
            if (sim >= threshold) {
                similarities.push_back({sim, j});
            }
        }
        sortTopKPairs(similarities, K);
        int topK = std::min(K, static_cast<int>(similarities.size()));
        for (int k = 0; k < topK; ++k) {
            edges.push_back({i, similarities[k].second});
            weights.push_back(similarities[k].first);
        }
    }

    if (edges.empty()) {
        return 0;
    }

    // 4. InfoMap community detection.
    infomap::Config config;
    config.directed = true;
    config.twoLevel = true;
    config.tuneIterationLimit = 1;
    config.silent = true;
    config.noFileOutput = true; // do not write any output files

    infomap::InfomapWrapper infomapWrapper(config);
    for (size_t e = 0; e < edges.size(); ++e) {
        infomapWrapper.addLink(static_cast<unsigned int>(edges[e].first),
                               static_cast<unsigned int>(edges[e].second),
                               static_cast<double>(weights[e]));
    }
    infomapWrapper.run();

    // Map each leaf node to its top-level module (= community).
    // Mirrors the reference: `for (auto it = infomapWrapper.iterTree(); !it.isEnd(); ++it)`
    // with `it->isLeaf()` / `it->physicalId` / `it.moduleIndex()`.
    unsigned int clusterId = 0;
    std::set<unsigned int> sampleIds;
    std::unordered_map<unsigned int, std::vector<unsigned int>> rets;
    for (auto it = infomapWrapper.iterTree(); !it.isEnd(); ++it) {
        if (it->isLeaf()) {
            unsigned int nodeId = it->physicalId;
            unsigned int community = it.moduleIndex();
            rets[community].push_back(nodeId);
            if (community > clusterId) clusterId = community;
            sampleIds.insert(nodeId);
        }
    }

    // 5. Isolated nodes -> own single-node cluster.
    // (Reference: independent nodes get a fresh clusterId each.)
    for (unsigned int i = 0; i < static_cast<unsigned int>(numFaces); ++i) {
        if (sampleIds.find(i) == sampleIds.end()) {
            clusterId++;
            rets[clusterId] = {i};
        }
    }

    // 6. HAC on community centroids.
    //
    // Faithful port of GYFaceClusterManager.mm: the similarity matrix is built
    // at the *community* level (N = number of communities), NOT at the face
    // level. Each community has one centroid row in `nodeFeatures` (the mean of
    // its member embeddings, unnormalized), and `simMatrix` is N x N.
    //
    // The reference iterates `rets` directly (hash-map order); we collect the
    // keys into a vector to keep stable indexing for nodeFeatures/simMatrix.
    std::vector<unsigned int> retKeys;
    retKeys.reserve(rets.size());
    for (const auto& kv : rets) retKeys.push_back(kv.first);
    int cc = static_cast<int>(retKeys.size());

    std::vector<ClusterNode> nodes;
    nodes.reserve(cc);

    // nodeFeatures: N x dims, one centroid row per community.
    std::vector<float> nodeFeatures(static_cast<size_t>(cc) * dims, 0.0f);
    for (int c = 0; c < cc; ++c) {
        unsigned int key = retKeys[c];
        float* retPtr = nodeFeatures.data() + c * dims;
        for (int d = 0; d < dims; ++d) retPtr[d] = 0.0f;

        const auto& members = rets[key];
        for (unsigned int nodeIdx : members) {
            const float* f = data.data() + static_cast<size_t>(nodeIdx) * dims;
            for (int d = 0; d < dims; ++d) retPtr[d] += f[d];
        }
        if (!members.empty()) {
            float scale = 1.0f / static_cast<float>(members.size());
            for (int d = 0; d < dims; ++d) retPtr[d] *= scale;
        }

        int avgAge = 30; // default >= 18 => no age penalty
        if (ages != nullptr && !members.empty()) {
            int sum = 0;
            for (unsigned int nodeIdx : members) sum += ages[nodeIdx];
            avgAge = sum / static_cast<int>(members.size());
        }
        nodes.emplace_back(static_cast<int>(key), avgAge);
    }

    // simMatrix: N x N, community-to-community centroid dot products.
    std::vector<float> simMatrix(static_cast<size_t>(cc) * cc, 0.0f);
    for (int i = 0; i < cc; ++i) {
        for (int j = i + 1; j < cc; ++j) {
            float s = dot(nodeFeatures.data() + i * dims,
                          nodeFeatures.data() + j * dims, dims);
            simMatrix[static_cast<size_t>(i) * cc + j] = s;
            simMatrix[static_cast<size_t>(j) * cc + i] = s;
        }
    }

    std::vector<std::vector<int>> closeNodes;
    auto hacRet = hac_merge_cosine(nodes, hac_sim_threshold, faceMergeThreshold,
                                   simMatrix, cc, hac_percent, closeNodes, rets);

    // 7. Assemble, filter, sort, remap to original indices.
    std::vector<std::vector<unsigned int>> result;
    for (auto& cluster : hacRet) {
        std::vector<unsigned int> ids;
        for (ClusterNode* node : cluster) {
            auto& r = rets[node->origin_id];
            ids.insert(ids.end(), r.begin(), r.end());
        }
        result.push_back(std::move(ids));
    }

    std::vector<std::vector<unsigned int>> filtered;
    for (auto& c : result) {
        if (static_cast<int>(c.size()) >= minClusterNum) filtered.push_back(std::move(c));
    }

    std::sort(filtered.begin(), filtered.end(), compareDescendingSize);
    sortClustersBySquaredDistance(filtered, data.data(), dims);

    for (int ci = 0; ci < static_cast<int>(filtered.size()); ++ci) {
        for (unsigned int nodeIdx : filtered[ci]) {
            clusterOfFace[dataIndices[nodeIdx]] = ci;
        }
    }

    return static_cast<int>(filtered.size());
}
