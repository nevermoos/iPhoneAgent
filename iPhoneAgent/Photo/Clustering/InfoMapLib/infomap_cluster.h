// infomap_cluster.h
//
// C API mirroring the reference project `GYFaceImageCluster` /
// `GYFaceClusterManager.firstClusterEmbeddings` exactly. All order-sensitive
// logic (L2 normalize -> lexicographic reorder -> directed KNN graph ->
// InfoMap community detection -> average-linkage HAC) runs inside this C++
// translation unit so the clustering result is byte-for-byte reproducible
// with the reference project.

#ifndef INFOMAP_CLUSTER_H
#define INFOMAP_CLUSTER_H

#ifdef __cplusplus
extern "C" {
#endif

/// Cluster face embeddings.
///
/// @param embeddings    Flat row-major array of `numFaces * dims` floats.
/// @param ages          Per-face age (>=0). Used for the <18 age penalty in HAC.
///                      Pass NULL to disable the age penalty (default age 30).
/// @param numFaces      Number of faces.
/// @param dims          Embedding dimension.
/// @param edgeThreshold Cosine threshold for KNN edges (reference `embeddingThreshold`, 0.65).
/// @param hacThreshold  Average-linkage merge threshold (reference `hacThreshold`, 0.25).
/// @param hacPercent    Top-percent used in average linkage (reference `hacPercent`, 0.5).
/// @param minClusterSize Minimum cluster size kept in the result (reference `clusterNumThreshold`, 3).
/// @param topKScale      KNN neighbour count scale: K = min(numFaces*topKScale + topKBase, topKCap).
/// @param topKBase       KNN neighbour count base.
/// @param topKCap        KNN neighbour count cap.
/// @param clusterOfFace Output buffer of size `numFaces`. Filled with a cluster label in
///                      [0, K) for every face that belongs to a kept cluster, or -1 otherwise.
/// @return              The number of clusters K.
int infomap_cluster_faces(const float* embeddings,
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
                          int* clusterOfFace);

#ifdef __cplusplus
}
#endif

#endif // INFOMAP_CLUSTER_H
