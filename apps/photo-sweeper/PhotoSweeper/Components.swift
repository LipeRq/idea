import AVKit
import PhotoSweepCore
import SwiftUI

/// 写真のサムネイル(粗い画像→高画質の順に表示)
struct ThumbnailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var displayScale
    let item: PhotoItem
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle().fill(.quaternary)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
                if item.kind == .video {
                    VStack {
                        Spacer()
                        HStack {
                            Image(systemName: "video.fill")
                            Text(Format.duration(item.duration))
                            Spacer()
                        }
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .shadow(radius: 2)
                        .padding(4)
                    }
                }
            }
            .task(id: item.id) {
                let size = CGSize(width: proxy.size.width * displayScale, height: proxy.size.height * displayScale)
                guard size.width > 0, size.height > 0 else { return }
                for await next in model.library.thumbnails(for: item.id, size: size) {
                    image = next
                }
            }
        }
        .accessibilityLabel(Format.accessibilityLabel(item))
    }
}

/// 動画の再生(スワイプで迷ったときに中身を確かめる)
struct VideoPlayerSheet: View {
    @Environment(AppModel.self) private var model
    let item: PhotoItem
    @State private var player: AVPlayer?

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player)
                    .onAppear { player.play() }
            } else {
                ProgressView("動画を読み込んでいます…")
            }
        }
        .task {
            if let playerItem = await model.library.playerItem(for: item.id) {
                player = AVPlayer(playerItem: playerItem)
            }
        }
        .onDisappear { player?.pause() }
    }
}

enum Format {
    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "yyyy年M月d日(E) H:mm"
        return f
    }()

    static func date(_ date: Date?) -> String {
        date.map { dateFormatter.string(from: $0) } ?? "日時不明"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func kind(_ kind: MediaKind) -> String {
        switch kind {
        case .photo: return "写真"
        case .screenshot: return "スクリーンショット"
        case .video: return "動画"
        }
    }

    static func accessibilityLabel(_ item: PhotoItem) -> String {
        "\(kind(item.kind))、\(date(item.creationDate))"
    }
}
