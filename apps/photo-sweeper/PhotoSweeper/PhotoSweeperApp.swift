import PhotoSweepCore
import SwiftUI

@main
struct PhotoSweeperApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.start() }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.access {
        case .notDetermined:
            AccessRequestView()
        case .denied:
            AccessDeniedView()
        case .loading:
            ProgressView("写真を読み込んでいます…")
        case .ready(let limited):
            MainTabView(limited: limited)
        }
    }
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    let limited: Bool

    var body: some View {
        TabView {
            SwipeHomeView(limited: limited)
                .tabItem { Label("スワイプ", systemImage: "hand.draw") }
            SimilarView()
                .tabItem { Label("似た写真", systemImage: "square.stack.3d.up") }
            AutoCandidatesView()
                .tabItem { Label("自動で探す", systemImage: "wand.and.stars") }
            DeleteListView()
                .tabItem { Label("削除リスト", systemImage: "trash") }
                .badge(model.store.deleteList.count)
        }
    }
}

struct AccessRequestView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
            Text("写真を整理する")
                .font(.title.bold())
            Text("写真ライブラリを読み込んで、似た写真や不要そうな写真を探します。解析はこの iPhone の中だけで行い、写真を外部に送ることはありません。")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("写真へのアクセスを許可する") {
                Task { await model.requestAccess() }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(32)
    }
}

struct AccessDeniedView: View {
    var body: some View {
        VStack(spacing: 16) {
            Text("写真へのアクセスが許可されていません")
                .font(.headline)
            Text("設定アプリで、このアプリに「すべての写真」へのアクセスを許可してください。")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            if let url = URL(string: UIApplication.openSettingsURLString) {
                Link("設定を開く", destination: url)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(32)
    }
}
