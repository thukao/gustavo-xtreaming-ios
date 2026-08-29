import SwiftUI
import AVKit

struct PlayerView: View {
    let item: MediaItem
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var errorText: String?
    @State private var timeObserver: Any?
    @State private var audioGroup: AVMediaSelectionGroup?
    @State private var subtitleGroup: AVMediaSelectionGroup?
    @State private var audioOptions: [AVMediaSelectionOption] = []
    @State private var subtitleOptions: [AVMediaSelectionOption] = []

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player).ignoresSafeArea()
                trackMenu.padding(.top, 12).padding(.trailing, 12)
            } else if let errorText {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.largeTitle)
                    Text(errorText).multilineTextAlignment(.center)
                    Button("Voltar") { dismiss() }
                }.foregroundStyle(.white).padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView("Abrindo \(item.name)…").tint(.red).foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await open() }
        .onDisappear { saveAndStop() }
    }

    @ViewBuilder
    private var trackMenu: some View {
        if !audioOptions.isEmpty || !subtitleOptions.isEmpty {
            Menu {
                if !audioOptions.isEmpty, let group = audioGroup {
                    Section("Áudio") {
                        ForEach(Array(audioOptions.enumerated()), id: \.offset) { _, option in
                            Button(option.displayName) { player?.currentItem?.select(option, in: group) }
                        }
                    }
                }
                if !subtitleOptions.isEmpty, let group = subtitleGroup {
                    Section("Legendas") {
                        Button("Desativar") { player?.currentItem?.select(nil, in: group) }
                        ForEach(Array(subtitleOptions.enumerated()), id: \.offset) { _, option in
                            Button(option.displayName) { player?.currentItem?.select(option, in: group) }
                        }
                    }
                }
            } label: {
                Image(systemName: "captions.bubble.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.55), in: Circle())
            }
        }
    }

    private func open() async {
        do {
            let url = try await app.resolveStreamURL(item)
            let newPlayer = AVPlayer(url: url)
            player = newPlayer
            store.addHistory(item)
            let saved = store.progress(item: item)
            if saved > 5 && item.kind != .live { await newPlayer.seek(to: CMTime(seconds: saved, preferredTimescale: 600)) }
            if item.kind != .live {
                timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: CMTime(seconds: 5, preferredTimescale: 1), queue: .main) { time in
                    Task { @MainActor in store.saveProgress(item: item, seconds: time.seconds) }
                }
            }
            loadTracks(from: newPlayer.currentItem)
            newPlayer.play()
        } catch { errorText = error.localizedDescription }
    }

    private func loadTracks(from currentItem: AVPlayerItem?) {
        guard let currentItem else { return }
        if let group = currentItem.asset.mediaSelectionGroup(forMediaCharacteristic: .audible) {
            audioGroup = group
            audioOptions = group.options
        }
        if let group = currentItem.asset.mediaSelectionGroup(forMediaCharacteristic: .legible) {
            subtitleGroup = group
            subtitleOptions = group.options
        }
    }

    private func saveAndStop() {
        if let player, item.kind != .live { store.saveProgress(item: item, seconds: player.currentTime().seconds) }
        if let timeObserver { player?.removeTimeObserver(timeObserver); self.timeObserver = nil }
        player?.pause()
        player = nil
    }
}
