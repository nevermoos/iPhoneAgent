import SwiftUI
import SwiftData

/// 人脉库首页：搜索框 + 标签筛选条 + 列表 / 网格展示。
struct PersonLibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \Person.updatedAt, order: .reverse) private var people: [Person]
    @StateObject private var viewModel = PersonLibraryViewModel()

    /// 所属 NavigationStack 的导航路径（用于 contextMenu 的「编辑」跳转）。
    @Binding var path: NavigationPath

    @State private var shareText: String?
    @State private var showShare = false

    var body: some View {
        FullScreenContainer {
            VStack(spacing: 0) {
                header
                searchBar
                tagBarContainer
                sectionHeader
                content
            }
        }
        .immersiveToolbar()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .relateoErrorAlert(message: $viewModel.errorMessage)
        .sheet(isPresented: $showShare) {
            if let shareText {
                ActivityView(items: [shareText])
            }
        }
    }

    // MARK: - 头部（自定义标题 + 副标题，对应设计稿）

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("人脉库")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Color.appTextPrimary)
                Text("\(people.count) 位联系人")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Color.appTextSecondary)
            }
            Spacer()
            HStack(spacing: Spacing.sm) {
                Button {
                    Haptics.selection()
                    path.append(Route.relationshipGraph)
                } label: {
                    Label("人脉图谱", systemImage: "point.3.connected.trianglepath.dotted")
                        .font(.appSubhead.weight(.semibold))
                        .padding(.horizontal, Spacing.md)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.fillSecondary))
                        .foregroundStyle(Color.appPrimary)
                }
                .buttonStyle(.plain)
                Button {
                    Haptics.selection()
                    path.append(Route.addSource)
                } label: {
                    Label("添加人脉", systemImage: "person.badge.plus")
                        .font(.appSubhead.weight(.semibold))
                        .padding(.horizontal, Spacing.md)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.appPrimary))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.selection()
                    path.append(Route.settings)
                } label: {
                    Image(systemName: "gearshape")
                        .font(.appSubhead.weight(.semibold))
                        .padding(.horizontal, Spacing.md)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.fillSecondary))
                        .foregroundStyle(Color.appTextSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
        .padding(.bottom, Spacing.xs)
        .padding(.horizontal, Spacing.md)
    }

    // MARK: - 搜索框（浅灰填充，圆角 16，对应设计稿）

    private var searchBar: some View {
        HStack(spacing: Spacing.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.appTextSecondary)
            TextField("搜索姓名、备注或标签", text: $viewModel.searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !viewModel.searchText.isEmpty {
                Button {
                    viewModel.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.appTextTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.system(size: 15))
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, 14)
        .background(Color.fillSecondary, in: RoundedRectangle(cornerRadius: Radius.lg))
        .padding(.horizontal, Spacing.md)
        .padding(.bottom, Spacing.sm)
    }

    // MARK: - 标签筛选条（白色圆角容器包裹，对应设计稿）

    private var tagBarContainer: some View {
        TagFilterBar(tags: viewModel.allTags(from: people), selectedTag: $viewModel.selectedTag)
            .padding(.horizontal, Spacing.xs)
            .padding(.vertical, Spacing.xxs)
            .background(Color.appSurface, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            .padding(.horizontal, Spacing.md)
            .padding(.bottom, Spacing.xs)
    }

    // MARK: - 分区头（「最近添加」+ 网格/列表切换同排，对应设计稿）

    private var sectionHeader: some View {
        HStack {
            Text(isFiltering ? "匹配结果 \(viewModel.filtered(people).count)" : "最近添加")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Color.appTextPrimary)
            Spacer()
            Button {
                withAnimation(AppMotion.for(reduce: reduceMotion, base: AppMotion.snappy)) {
                    viewModel.isGridView.toggle()
                }
                Haptics.selection()
            } label: {
                Image(systemName: viewModel.isGridView ? "square.grid.2x2" : "list.bullet")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.appTextSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("切换展示方式")
        }
        .padding(.horizontal, Spacing.md)
        .padding(.top, Spacing.xs)
        .padding(.bottom, Spacing.xs)
    }

    // MARK: - 子视图

    @ViewBuilder
    private var content: some View {
        let filtered = viewModel.filtered(people)
        if filtered.isEmpty {
            emptyState
        } else if viewModel.isGridView {
            ScrollView {
                PersonGridView(people: filtered)
                    .padding(.top, Spacing.xs)
            }
            .scrollContentBackground(.hidden)
        } else {
            List {
                ForEach(filtered, id: \.id) { person in
                    NavigationLink(value: Route.personDetail(id: person.id)) {
                        PersonRowView(person: person, matchedID: person.id.uuidString)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            delete(person)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                    .contextMenu {
                        Button {
                            edit(person)
                        } label: {
                            Label("编辑", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            delete(person)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                        Button {
                            shareText = "\(person.name)（relateo 人脉）"
                            showShare = true
                        } label: {
                            Label("分享", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                Haptics.notify(.success)
            }
        }
    }

    /// 当前是否处于搜索 / 标签筛选状态。
    private var isFiltering: Bool {
        !viewModel.searchText.isBlank || viewModel.selectedTag != nil
    }

    private var emptyState: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: "person.2.slash")
                .font(.system(size: 42))
                .foregroundStyle(Color.appTextSecondary)
            Text(people.isEmpty ? "还没有人脉，去「添加」录入吧" : "没有匹配的人脉")
                .appStyle(.subheadline)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 交互

    private func delete(_ person: Person) {
        withAnimation(AppMotion.for(reduce: reduceMotion, base: AppMotion.spring)) {
            modelContext.delete(person)
            try? modelContext.save()
        }
        Haptics.notify(.warning)
    }

    private func edit(_ person: Person) {
        path.append(Route.personEdit(id: person.id))
    }
}

/// 系统分享面板（UIActivityViewController 封装）。
private struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

#Preview {
    NavigationStack {
        PersonLibraryView(path: .constant(NavigationPath()))
            .modelContainer(.preview)
    }
}
