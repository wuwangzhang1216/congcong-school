import SwiftUI

/// Even on a first launch without connectivity, show how much space the book needs.
struct BookDownloadSection: View {
    let bookId: String
    @ObservedObject var downloader: AssetDownloader
    var onComplete: () -> Void = {}
    @State private var refreshing = false

    var body: some View {
        if let entry = downloader.manifest?.books.first(where: { $0.bookId == bookId }) {
            BookDownloadCard(entry: entry, downloader: downloader, onComplete: onComplete)
        } else {
            Text("暂时无法获取课本大小。请连接网络后重试，或换一本已下载的课本。")
                .duoFont(.body).foregroundStyle(DuoColors.inkMuted)
            Button(refreshing ? "正在获取课本信息…" : "重新获取课本信息") {
                refreshing = true
                Task {
                    defer { refreshing = false }
                    _ = try? await downloader.loadManifest()
                }
            }
            .buttonStyle(ChunkyButtonStyle(.secondary))
            .disabled(refreshing)
        }
    }
}

struct BookDownloadCard: View {
    let entry: ManifestEntry
    @ObservedObject var downloader: AssetDownloader
    var onComplete: () -> Void = {}

    private var progress: Double { downloader.bookProgress[entry.bookId] ?? 0 }
    private var inFlight: Bool { downloader.inFlight.contains(entry.bookId) }
    private var error: String? { downloader.bookErrors[entry.bookId] }
    private var sizeText: String {
        ByteCountFormatter.string(fromByteCount: entry.data.bytes + entry.audio.bytes, countStyle: .file)
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(DuoColors.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("下载课本和音频").duoFont(.subhead).foregroundStyle(DuoColors.ink)
                    Text("\(sizeText) · 下载后可以离线学习").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
                }
                Spacer(minLength: 0)
            }
            if inFlight {
                DownloadProgress(entry: entry, downloader: downloader)
            } else {
                if let error {
                    Text(error).duoFont(.body).foregroundStyle(DuoColors.errorInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(error == nil ? "下载课本" : "重试下载") {
                    downloader.start(entry)
                }
                .buttonStyle(ChunkyButtonStyle(.secondary))
                .accessibilityIdentifier("book-download")
            }
        }
        .learningCard()
        .onChange(of: inFlight) { _, running in
            if !running, progress == 1, error == nil {
                HapticEngine.shared.success()
                onComplete()
            }
        }
    }
}
