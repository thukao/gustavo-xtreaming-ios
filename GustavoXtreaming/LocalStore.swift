import Foundation

@MainActor
final class LocalStore: ObservableObject {
    @Published var favorites: Set<String> = []
    @Published var resume: [String: Double] = [:]
    @Published var history: [String] = []
    @Published var parentPIN: String = "0000"
    private let defaults = UserDefaults.standard

    init() { load() }

    func toggleFavorite(_ item: MediaItem) {
        let key = favoriteKey(item)
        if favorites.contains(key) { favorites.remove(key) } else { favorites.insert(key) }
        save()
    }
    func isFavorite(_ item: MediaItem) -> Bool { favorites.contains(favoriteKey(item)) }
    func saveProgress(item: MediaItem, seconds: Double) { resume[favoriteKey(item)] = seconds; save() }
    func progress(item: MediaItem) -> Double { resume[favoriteKey(item)] ?? 0 }
    func addHistory(_ item: MediaItem) {
        let key = favoriteKey(item)
        history.removeAll { $0 == key }
        history.insert(key, at: 0)
        if history.count > 100 { history = Array(history.prefix(100)) }
        save()
    }
    func clearHistory() { history.removeAll(); save() }
    func setPIN(_ pin: String) { parentPIN = pin; save() }

    private func favoriteKey(_ item: MediaItem) -> String { "\(item.kind.rawValue):\(item.id)" }
    private func load() {
        favorites = Set(defaults.stringArray(forKey: "gx.favorites") ?? [])
        resume = (defaults.dictionary(forKey: "gx.resume") as? [String: Double]) ?? [:]
        history = defaults.stringArray(forKey: "gx.history") ?? []
        parentPIN = defaults.string(forKey: "gx.parent.pin") ?? "0000"
    }
    private func save() {
        defaults.set(Array(favorites), forKey: "gx.favorites")
        defaults.set(resume, forKey: "gx.resume")
        defaults.set(history, forKey: "gx.history")
        defaults.set(parentPIN, forKey: "gx.parent.pin")
    }
}
