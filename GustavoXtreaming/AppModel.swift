import Foundation

@MainActor
final class AppModel: ObservableObject {
    enum State { case checking, needsActivation, ready, error(String) }

    @Published var state: State = .checking
    @Published var profiles: [PortalProfile] = []
    @Published var selectedProfile: PortalProfile?
    @Published var message = ""
    @Published var categories: [MediaCategory] = []
    @Published var items: [MediaItem] = []
    @Published var isLoading = false

    func start() async { await refreshActivation() }

    func refreshActivation() async {
        guard !isLoading else { return }
        isLoading = true
        message = "Verificando ativação…"
        state = .checking
        defer { isLoading = false }

        do {
            let payload = try await ActivationService.shared.activate()
            message = payload.message
            profiles = payload.profiles
            selectedProfile = payload.profiles.first

            if payload.active, let first = payload.profiles.first {
                selectedProfile = first
                state = .ready
            } else {
                state = .needsActivation
            }
        } catch {
            message = error.localizedDescription
            state = .error(error.localizedDescription)
        }
    }

    func load(kind: MediaItem.Kind, categoryID: String? = nil) async {
        guard let profile = selectedProfile else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            switch profile.type {
            case .xtream:
                let service = XtreamService(profile: profile)
                if categoryID == nil { categories = try await service.categories(kind: kind) }
                items = try await service.items(kind: kind, categoryID: categoryID)
            case .m3u:
                categories = []
                items = try await M3UService().load(urlString: profile.playlistURL.isEmpty ? profile.serverURL : profile.playlistURL)
            case .stalker:
                let service = StalkerService(profile: profile)
                try await service.handshake()
                if categoryID == nil { categories = try await service.categories(kind: kind) }
                items = try await service.items(kind: kind, categoryID: categoryID)
            }
        } catch {
            state = .error(error.localizedDescription)
        }
    }

    func resolveStreamURL(_ item: MediaItem) async throws -> URL {
        guard let profile = selectedProfile else { throw AppError.invalidURL }
        var value = item.streamURL
        switch profile.type {
        case .xtream:
            value = XtreamService(profile: profile).streamURL(for: item)
        case .stalker:
            if let command = value {
                let mediaType = item.kind == .live ? "itv" : (item.kind == .series ? "series" : "vod")
                value = try await StalkerService(profile: profile).playableURL(command: command, mediaType: mediaType)
            }
        case .m3u: break
        }
        guard let value, let url = URL(string: value) else { throw AppError.invalidURL }
        return url
    }
}
