import SwiftUI

/// One book's learning path — snake-shaped PathMap with lesson nodes,
/// claimable chest slots (every 5th lesson per unit) and side entries for
/// stories / reading.
struct BookDetailView: View {
    let bookId: String
    var stageLabel: String? = nil
    @ObservedObject var progressStore: ProgressStore
    @ObservedObject var downloader: AssetDownloader
    @Binding var path: [AppRoute]

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var outline: Outline?
    @State private var loadError: String?
    @State private var lessons: [PathLessonMeta] = []
    /// 单元挑战槽位（outline 声明 + 本地 exam 课文件都齐才有）。
    @State private var examSlots: [ExamSlot] = []
    /// 课文听读 / 课外故事入口按数据实际存在与否条件渲染（content-8）。
    @State private var hasPassages = false
    @State private var hasStories = false
    /// A path chest the learner tapped and is currently opening.
    @State private var activeChest: ActiveChest?
    /// 0 红心预拦截（ioslesson-2）：和首页路径一样，没心先弹红心详情。
    @State private var showZeroHeartsSheet = false

    private struct ActiveChest: Identifiable { let id: String }

    var body: some View {
        Group {
            if let outline {
                content(outline: outline)
            } else if loadError != nil {
                LearningCelebrationBody {
                    VStack(spacing: Space.l) {
                        MascotView(mood: .think, size: 110)
                            .accessibilityHidden(true)
                        Text("下载课本后可离线练习")
                            .duoFont(.heading).foregroundStyle(DuoColors.ink)
                        BookDownloadSection(bookId: bookId, downloader: downloader) { load() }
                    }
                    .multilineTextAlignment(.center)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(outline?.textbook ?? "课本")
        .navigationBarTitleDisplayMode(.inline)
        .task { load() }
    }

    private func content(outline: Outline) -> some View {
        ZStack(alignment: .top) {
            DuoColors.darkBg.ignoresSafeArea()

            VStack(spacing: 0) {
                // Use the same reading shortcuts as the home map.
                // Only shown for books that actually ship the content, so a
                // math book no longer advertises empty 课文/故事 lists.
                if hasPassages || hasStories {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: Space.s))
                        : AnyLayout(HStackLayout(spacing: Space.m))
                    layout {
                        if hasPassages {
                            BookShortcut(label: "课文听读", icon: .audio) {
                                path.append(.reading(bookId: bookId))
                            }
                        }
                        if hasStories {
                            BookShortcut(label: "课外故事", icon: .story) {
                                path.append(.stories(bookId: bookId))
                            }
                        }
                    }
                    .frame(maxWidth: LearningLayout.contentWidth)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                }

                // Snake-shaped PathMap
                PathMapView(
                    bookId: bookId,
                    lessons: buildPathNodes(),
                    onTap: { node in
                        if node.kind == .chest {
                            activeChest = ActiveChest(id: node.id)
                        } else {
                            // 0 红心预拦截（ioslesson-2）：先结算回复计时器再看余量，
                            // 没红心就弹红心详情（倒计时 + 宝石补满），不进课 ——
                            // 与首页路径入口完全一致。
                            guard hasHeartToSpend() else { return }
                            path.append(.lesson(bookId: bookId, lessonId: node.id))
                        }
                    },
                    stageLabel: stageLabel,
                    onGuideTap: { unitNumber in
                        path.append(.guide(bookId: bookId, unitNumber: unitNumber))
                    },
                    onJumpTap: { unitNumber in
                        // 跳级失败要扣 1 心 —— 0 心时先弹补心，别让孩子白考，
                        // 更别让点击「什么都没发生」。
                        guard hasHeartToSpend() else { return }
                        path.append(.jumpTest(bookId: bookId, unitNumber: unitNumber))
                    }
                )
            }
        }
        // Chest open modal — full-screen cover so the back button / tab bar
        // can't be tapped mid-claim; rolls the reward, then banks + marks it.
        .fullScreenCover(item: $activeChest) { chest in
            ChestModalView(
                onClaim: { gems in
                    progressStore.addGems(gems)
                    progressStore.claimChest(chest.id)
                },
                onDismiss: { activeChest = nil }
            )
            .presentationBackground(.clear)
        }
        // 0 心预拦截：先看倒计时/补心，别把孩子放进一节答不了错的课。
        .sheet(isPresented: $showZeroHeartsSheet) {
            HeartDetailSheet(progressStore: progressStore)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    /// 结算红心恢复计时器后判断还能不能开一局。没心时给触感 + 弹红心详情，
    /// 返回 false 让调用方停下 —— 静默 return 会让点击像坏掉了一样。
    private func hasHeartToSpend() -> Bool {
        progressStore.tickHeartRecharge()
        guard progressStore.hearts > 0 else {
            HapticEngine.shared.wrong()
            showZeroHeartsSheet = true
            return false
        }
        return true
    }

    /// Lesson + chest nodes for the path (shared builder with the Home tab).
    private func buildPathNodes() -> [PathMapNode] {
        PathNodeBuilder.nodes(
            bookId: bookId,
            lessons: lessons,
            progressStore: progressStore,
            examSlots: examSlots
        )
    }

    // MARK: - Loading

    private func load() {
        do {
            let outline = try DataLoader.shared.loadOutline(bookId: bookId)
            self.outline = outline
            self.lessons = outline.pathLessonMetas(bookId: bookId)
            self.examSlots = outline.examSlots(bookId: bookId)
            // Ground truth after download is the file itself (hasPassages /
            // hasStories flags in the site index can lag behind the data zip).
            self.hasPassages = (((try? DataLoader.shared.loadPassages(bookId: bookId)) ?? nil)?.passages.isEmpty == false)
            self.hasStories = (((try? DataLoader.shared.loadStories(bookId: bookId)) ?? nil)?.stories.isEmpty == false)
            self.loadError = nil
        } catch {
            self.loadError = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        }
    }

}

struct BookShortcut: View {
    let label: String
    let icon: TrailActivityIcon.Kind
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                TrailActivityIcon(kind: icon, size: 26).accessibilityHidden(true)
                Text(label).duoFont(.body, weight: .bold)
                    .foregroundStyle(DuoColors.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(DuoColors.bgSoft, in: .rect(cornerRadius: Radius.control))
            .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityLabel(label)
    }
}

/// Keep the same positions and selected state on both shelves, regardless of
/// whether they are presented during setup or over the learning path.
struct GradeShelfGrid: View {
    let schoolSystem: String
    @Binding var grade: Int
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let columns = typeSize.isAccessibilitySize ? 2 : 3
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
            ForEach(1...(schoolSystem == "5-4" ? 5 : 6), id: \.self) { number in
                let selected = grade == number
                let border = selected ? DuoColors.selectedBorder : DuoColors.border
                Button {
                    HapticEngine.shared.tap()
                    grade = number
                } label: {
                    Text("\(number) 年级").duoFont(.button, weight: .bold)
                        .foregroundStyle(selected ? DuoColors.linkInk : DuoColors.inkMuted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selected ? DuoColors.selectedFill : DuoColors.surface,
                                    in: .rect(cornerRadius: Radius.card))
                        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(border, lineWidth: 2) }
                }
                .buttonStyle(ChunkyChipStyle(ledgeColor: border, isCapsule: false, depth: 2))
                .animation(reduced ? nil : Motion.press, value: selected)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
    }
}

/// Keep the available subjects in sight even on the shortest iPhone.
/// The grade / system may change while an edition is still downloading.
struct SubjectShelfTabs: View {
    let books: [Book]
    @Binding var selection: SubjectId?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var underline

    static func visibleBooks(_ books: [Book], selection: SubjectId?) -> [Book] {
        let current = resolved(books, selection: selection)
        return books.filter { ($0.subject ?? .math) == current }
    }

    private static func resolved(_ books: [Book], selection: SubjectId?) -> SubjectId {
        if let selection, books.contains(where: { ($0.subject ?? .math) == selection }) {
            return selection
        }
        return books.first?.subject ?? .math
    }

    var body: some View {
        let current = Self.resolved(books, selection: selection)
        let subjects = SubjectId.allCases.filter { id in
            books.contains(where: { ($0.subject ?? .math) == id })
        }
        if subjects.count > 1 {
            HStack(spacing: 6) {
                ForEach(subjects, id: \.self) { id in
                    let cfg = Subjects.resolve(id)
                    let active = current == id
                    Button {
                        guard !active else { return }
                        HapticEngine.shared.tap()
                        withAnimation(reduced ? nil : Motion.reveal) { selection = id }
                    } label: {
                        Text(cfg.label).duoFont(.body, weight: .heavy)
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .foregroundStyle(active ? DuoColors.ink : DuoColors.inkMuted)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                            .overlay(alignment: .bottom) {
                                if active {
                                    Capsule().fill(cfg.accent).frame(height: 4)
                                        .matchedGeometryEffect(id: "tab", in: underline)
                                        .padding(.horizontal, 6)
                                }
                            }
                    }
                    .buttonStyle(StudyPressStyle())
                    .accessibilityIdentifier("subject-\(id.rawValue)")
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .background(alignment: .bottom) { Rectangle().fill(DuoColors.border).frame(height: 2) }
        }
    }
}

/// A single illustration for each book, shared by both shelves and setup.
struct TextbookSpine: View {
    let book: Book
    var body: some View {
        let subject = Subjects.resolve(book: book)
        let cover = DuoColors.underWhite(subject.accent)
        let binding = DuoColors.darken(cover)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 9).fill(binding)
            RoundedRectangle(cornerRadius: 5).fill(.white)
                .padding(3).padding(.top, 41)
            RoundedRectangle(cornerRadius: 8).fill(cover.gradient)
                .overlay {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.20), lineWidth: 1.5)
                }
                .padding(.bottom, 7)
            // A ribbon marks the volume, so the two covers are distinguishable at a glance.
            Image(systemName: "bookmark.fill")
                .font(.system(size: 13, weight: .black))
                .foregroundStyle(book.semesterName.hasPrefix("上") ? DuoColors.bee : DuoColors.iguana)
                .offset(x: 34, y: 46)
            Capsule().fill(binding).frame(width: 3, height: 42)
                .offset(x: 6, y: 4)
            VStack(spacing: 3) {
                Text(subject.label).font(.system(size: 14, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                HStack(spacing: 3) {
                    ForEach(0..<(book.semesterName.hasPrefix("上") ? 1 : 2), id: \.self) { _ in
                        Capsule().fill(.white.opacity(0.8)).frame(width: 10, height: 3)
                    }
                }
            }
            .frame(width: 40, height: 48)
            .offset(x: 10)
        }
        .frame(width: 52, height: 57)
        .accessibilityHidden(true)
    }
}
