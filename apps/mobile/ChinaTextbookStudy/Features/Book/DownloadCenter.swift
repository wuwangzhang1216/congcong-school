import SwiftUI

struct DownloadEntryButton: View {
    @ObservedObject private var downloader = AssetDownloader.shared
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill").font(.system(size: 26, weight: .bold))
                    .foregroundStyle(DuoColors.linkInk)
                VStack(alignment: .leading, spacing: 3) {
                    Text("下载管理").duoFont(.subhead).foregroundStyle(DuoColors.ink)
                    Text(detail).duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.body.bold()).foregroundStyle(DuoColors.inkMuted)
            }
            .frame(minHeight: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("resource-center")
        .sheet(isPresented: $open) { DownloadCenter(downloader: downloader) }
    }

    private var detail: String {
        if !downloader.inFlight.isEmpty { return "\(downloader.inFlight.count) 本处理中 · 查看进度" }
        if !downloader.bookErrors.isEmpty { return "\(downloader.bookErrors.count) 本需要重试" }
        return "离线课本、音频与存储空间"
    }
}

struct DownloadProgress: View {
    let entry: ManifestEntry
    @ObservedObject var downloader: AssetDownloader
    private var phase: AssetDownloader.Phase { downloader.phases[entry.id] ?? .queued }
    private var progress: Double { downloader.bookProgress[entry.id] ?? 0 }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                if phase != .queued { ProgressView().controlSize(.small).accessibilityHidden(true) }
                Text(phase.rawValue).duoFont(.caption).foregroundStyle(DuoColors.linkInk)
                Spacer()
                if phase == .book || phase == .audio {
                    Text("\(Int(progress * 100))%").duoNumeral(.caption).foregroundStyle(DuoColors.linkInk)
                }
                if phase != .installing && phase != .removing {
                    Button("取消") { downloader.cancel(entry.id) }
                        .duoFont(.caption).foregroundStyle(DuoColors.linkInk)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("cancel-\(entry.id)")
                }
            }
            if phase != .queued && phase != .removing {
                StyledProgressBar(progress: progress, height: 10, fillColor: DuoColors.macaw)
                    .accessibilityLabel("下载进度")
            }
        }
    }
}

struct DownloadCenter: View {
    @ObservedObject var downloader: AssetDownloader
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @State private var query = ""
    @State private var searching = false
    @State private var filter = Filter.all
    @State private var books: [Book] = []
    @State private var removing: Book?
    @State private var loading = true
    @State private var storage: String?
    private enum Filter: String, CaseIterable { case all = "全部", tasks = "任务", offline = "已下载" }

    private var shown: [Book] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return books.filter { book in
            guard (book.fullName + book.gradeName + book.semesterName + (book.subjectName ?? ""))
                .localizedStandardContains(text) || text.isEmpty || String(book.grade) == text else { return false }
            switch filter {
            case .tasks: return pending(book.id)
            case .offline: return downloader.isBookDownloaded(book.id)
            case .all: return true
            }
        }
    }

    private func pending(_ id: String) -> Bool {
        downloader.inFlight.contains(id) || downloader.bookErrors[id] != nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Picker("资源状态", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { f in
                        let n = downloader.inFlight.union(downloader.bookErrors.keys).count
                        Text(f == .tasks && n > 0 ? "任务 \(n)" : f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 18)
                if loading {
                    Spacer()
                    ProgressView("正在读取课本目录…")
                    Spacer()
                } else if books.isEmpty || downloader.manifest == nil {
                    Spacer()
                    Text("暂时无法读取课本目录").duoFont(.subhead)
                    Button("重新加载") { Task { await load() } }.frame(minHeight: 44)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            summary
                            if shown.isEmpty {
                                Text(!query.isEmpty ? "没有找到这本课本，试试年级或学科。" :
                                     filter == .tasks ? "没有进行中的任务" : "还没有完整下载的课本")
                                    .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
                                    .frame(maxWidth: .infinity).padding(.top, 28)
                                Button("查看全部课本") { searching = false; query = ""; filter = .all }
                                    .buttonStyle(ChunkyButtonStyle(.secondary))
                            }
                            ForEach(shown) { book in
                                if let entry = downloader.manifest?.books.first(where: { $0.id == book.id }) {
                                    row(book, entry: entry)
                                }
                            }
                        }.learningContent()
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .background(DuoColors.bg.ignoresSafeArea())
            .navigationTitle("下载管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("downloads-done")
                }
            }
            .searchable(text: $query, isPresented: $searching, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索课本、年级或学科")
            .task { await load() }
            .task(id: downloader.libraryRevision) {
                let root = DataLoader.shared.sandboxDataRoot.deletingLastPathComponent()
                let bytes = await Task.detached(priority: .utility) { Self.usedBytes(root) }.value
                guard !Task.isCancelled else { return }
                storage = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            }
            .alert("移除离线资源？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { book in
                Button("移除", role: .destructive) { downloader.remove(book.id) }
                Button("取消", role: .cancel) {}
            } message: { book in
                Text("将移除《\(book.fullName)》和本册独用的音频。学习记录与错题会保留，之后可以重新下载。")
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(storage.map { "课本与音频已用 \($0)" } ?? "正在统计占用空间…", systemImage: "internaldrive.fill")
                .duoFont(.subhead).foregroundStyle(DuoColors.linkInk)
            Text("每次下载一本，包含课本和音频。可以关闭此页继续学习。内置课本无需下载即可练习。")
                .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).background(DuoColors.selectedFill, in: .rect(cornerRadius: Radius.card))
    }

    private func row(_ book: Book, entry: ManifestEntry) -> some View {
        let installed = downloader.isBookDownloaded(book.id)
        let partial = !installed && downloader.hasBookData(book.id)
        let busy = downloader.inFlight.contains(book.id)
        let problem = downloader.bookErrors[book.id]
        let layout = type >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                      : AnyLayout(HStackLayout(spacing: 10))
        return VStack(alignment: .leading, spacing: 10) {
            layout {
                VStack(alignment: .leading, spacing: 6) {
                    Text(book.fullName).duoFont(.subhead).foregroundStyle(DuoColors.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if installed {
                        Label("已下载 · 可离线学习", systemImage: "checkmark.circle.fill")
                            .duoFont(.caption).foregroundStyle(DuoColors.successInk)
                    } else {
                        if partial {
                            Text("可离线练习 · 含部分音频").duoFont(.caption).foregroundStyle(DuoColors.successInk)
                        }
                        Text("课本 \(size(entry.data.bytes)) · 音频 \(size(entry.audio.bytes))")
                            .duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                if !busy {
                    if installed && AssetDownloader.removable(entry.id) {
                        Button("移除") { removing = book }
                            .disabled(!downloader.inFlight.isEmpty)
                            .frame(minWidth: 56, minHeight: 44)
                            .accessibilityIdentifier("remove-\(entry.id)")
                    } else if !installed {
                        Button { downloader.start(entry) } label: {
                            Text(problem != nil ? "重试" : partial ? "补全" : "下载")
                                .duoFont(.subhead).foregroundStyle(DuoColors.linkInk)
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .background(DuoColors.selectedFill, in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(book.fullName)
                        .accessibilityIdentifier("download-\(entry.id)")
                    } else {
                        Text("内置").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                    }
                }
            }
            if busy { DownloadProgress(entry: entry, downloader: downloader) }
            if let problem { Text(problem).duoFont(.caption).foregroundStyle(DuoColors.errorInk) }
        }.learningCard()
    }

    private func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    private func load() async {
        loading = true
        defer { loading = false }
        if downloader.manifest == nil, downloader.loadCachedManifest() == nil {
            _ = try? await downloader.loadManifest()
        }
        let all = (try? DataLoader.shared.loadSiteIndex().books) ?? (try? DataLoader.shared.loadSeedIndex().books) ?? []
        let active = ProgressStore.shared.activeBookId
        func priority(_ b: Book) -> Int {
            pending(b.id) ? 0 : b.id == active ? 1 : downloader.hasBookData(b.id) ? 2 : 3
        }
        books = all.sorted { priority($0) < priority($1) }
    }

    private nonisolated static func usedBytes(_ root: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
        var total: Int64 = 0
        for folder in ["audio", "data"] {
            if let list = FileManager.default.enumerator(at: root.appendingPathComponent(folder),
                                                          includingPropertiesForKeys: Array(keys)) {
                for case let url as URL in list {
                    guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
                    total += Int64(values.fileSize ?? 0)
                }
            }
        }
        return total
    }
}
