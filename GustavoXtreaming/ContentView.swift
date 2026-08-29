import SwiftUI

struct ContentView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var store: LocalStore

    var body: some View {
        Group {
            switch app.state {
            case .checking: SplashView()
            case .needsActivation: ActivationView()
            case .ready: HomeView()
            case .error(let message): ErrorView(message: message)
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct SplashView: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 24) {
                Image("Logo").resizable().scaledToFit().frame(maxWidth: 280)
                ProgressView().tint(.red)
                Text("Carregando…").foregroundStyle(.secondary)
            }
        }
    }
}

private struct ActivationView: View {
    @EnvironmentObject var app: AppModel
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 20) {
                Image("Logo").resizable().scaledToFit().frame(maxWidth: 260)
                Text("ATIVE SEU APLICATIVO").font(.title2.bold())
                Text("Informe o código abaixo no seu painel para liberar o acesso.").multilineTextAlignment(.center).foregroundStyle(.secondary)
                Text(DeviceIdentity.shared.displayCode).font(.system(.title3, design: .monospaced).bold()).padding().background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                if !app.message.isEmpty { Text(app.message).font(.footnote).foregroundStyle(.secondary) }
                Button {
                    Task { await app.refreshActivation() }
                } label: {
                    HStack(spacing: 10) {
                        if app.isLoading { ProgressView().tint(.white) }
                        Text(app.isLoading ? "VERIFICANDO…" : "VERIFICAR ATIVAÇÃO")
                    }
                }
                .disabled(app.isLoading)
                .buttonStyle(.borderedProminent).tint(.red)
            }.padding(28)
        }
    }
}

private struct ErrorView: View {
    let message: String
    @EnvironmentObject var app: AppModel
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark").font(.system(size: 46))
            Text("Não foi possível carregar").font(.title2.bold())
            Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Tentar novamente") { Task { await app.refreshActivation() } }.buttonStyle(.borderedProminent).tint(.red)
        }.padding()
    }
}

private struct HomeView: View {
    @EnvironmentObject var app: AppModel
    @State private var selection = 0
    var body: some View {
        TabView(selection: $selection) {
            LibraryView(kind: .live, title: "Ao Vivo", icon: "tv.fill").tag(0).tabItem { Label("Ao Vivo", systemImage: "tv.fill") }
            LibraryView(kind: .movie, title: "Filmes", icon: "film.fill").tag(1).tabItem { Label("Filmes", systemImage: "film.fill") }
            LibraryView(kind: .series, title: "Séries", icon: "rectangle.stack.fill").tag(2).tabItem { Label("Séries", systemImage: "rectangle.stack.fill") }
            SearchView().tag(3).tabItem { Label("Pesquisar", systemImage: "magnifyingglass") }
            SettingsView().tag(4).tabItem { Label("Ajustes", systemImage: "gearshape.fill") }
        }.tint(.red)
    }
}

private struct LibraryView: View {
    let kind: MediaItem.Kind
    let title: String
    let icon: String
    @EnvironmentObject var app: AppModel
    @State private var selectedCategory: String?
    @State private var query = ""

    private var filtered: [MediaItem] {
        query.isEmpty ? app.items : app.items.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if app.isLoading { ProgressView("Carregando…") }
                else {
                    List {
                        if !app.categories.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack {
                                    categoryButton("Todos", id: nil)
                                    ForEach(app.categories) { category in categoryButton(category.name, id: category.id) }
                                }.padding(.vertical, 6)
                            }.listRowSeparator(.hidden)
                        }
                        ForEach(filtered) { item in NavigationLink(value: item) { MediaRow(item: item) } }
                    }.listStyle(.plain)
                }
            }
            .navigationTitle(title)
            .searchable(text: $query, prompt: "Pesquisar \(title.lowercased())")
            .task(id: kind.rawValue + (app.selectedProfile?.id.uuidString ?? "")) { await app.load(kind: kind) }
            .navigationDestination(for: MediaItem.self) { item in MediaDetailView(item: item) }
        }
    }

    private func categoryButton(_ title: String, id: String?) -> some View {
        Button(title) {
            selectedCategory = id
            Task { await app.load(kind: kind, categoryID: id) }
        }
        .buttonStyle(.bordered)
        .tint(selectedCategory == id ? .red : .gray)
    }
}

private struct MediaRow: View {
    let item: MediaItem
    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: item.image ?? "")) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else { RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.08)).overlay(Image(systemName: item.kind == .live ? "tv" : "play.rectangle")) }
            }.frame(width: 78, height: 58).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 5) {
                Text(item.name).font(.headline).lineLimit(2)
                if let year = item.year { Text(year).font(.caption).foregroundStyle(.secondary) }
            }
        }.padding(.vertical, 4)
    }
}

private struct MediaDetailView: View {
    let item: MediaItem
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var store: LocalStore
    @State private var details: SeriesDetails?
    @State private var showingPlayer = false
    @State private var epg: [EPGEntry] = []
    @State private var catchupItem: MediaItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                AsyncImage(url: URL(string: item.image ?? details?.cover ?? "")) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() } else { Color.white.opacity(0.05) }
                }.frame(maxHeight: 300).clipShape(RoundedRectangle(cornerRadius: 16))
                Text(details?.title ?? item.name).font(.title.bold())
                if let text = details?.plot ?? item.description, !text.isEmpty { Text(text).foregroundStyle(.secondary) }
                HStack {
                    if item.kind != .series {
                        Button { showingPlayer = true } label: { Label("Assistir", systemImage: "play.fill") }.buttonStyle(.borderedProminent).tint(.red)
                    }
                    Button { store.toggleFavorite(item) } label: { Label(store.isFavorite(item) ? "Favorito" : "Favoritar", systemImage: store.isFavorite(item) ? "heart.fill" : "heart") }.buttonStyle(.bordered)
                }
                if item.kind == .live && !epg.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Programação").font(.title3.bold())
                        ForEach(epg.prefix(8)) { entry in
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.title).font(.subheadline.bold())
                                    Text("\(entry.start.formatted(date: .omitted, time: .shortened)) – \(entry.end.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                                    if !entry.description.isEmpty { Text(entry.description).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                }
                                Spacer()
                                if entry.hasArchive {
                                    Button { openCatchup(entry) } label: { Image(systemName: "clock.arrow.circlepath") }.buttonStyle(.bordered)
                                }
                            }.padding(.vertical, 4)
                        }
                    }
                }
                if let details {
                    ForEach(details.seasons) { season in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(season.name).font(.title3.bold())
                            ForEach(season.episodes) { episode in
                                NavigationLink(value: episode) { HStack { Image(systemName: "play.circle.fill"); Text(episode.name); Spacer() } }.buttonStyle(.plain).padding(.vertical, 5)
                            }
                        }
                    }
                }
            }.padding()
        }
        .navigationDestination(for: MediaItem.self) { episode in MediaDetailView(item: episode) }
        .task {
            await loadSeriesIfNeeded()
            await loadEPGIfNeeded()
        }
        .fullScreenCover(isPresented: $showingPlayer) { PlayerView(item: item).environmentObject(app).environmentObject(store) }
        .fullScreenCover(item: $catchupItem) { archive in PlayerView(item: archive).environmentObject(app).environmentObject(store) }
    }

    private func loadSeriesIfNeeded() async {
        guard item.kind == .series, let sid = item.seriesID, let profile = app.selectedProfile, profile.type == .xtream else { return }
        details = try? await XtreamService(profile: profile).seriesDetails(id: sid)
    }

    private func loadEPGIfNeeded() async {
        guard item.kind == .live, let streamID = item.streamID, let profile = app.selectedProfile, profile.type == .xtream else { return }
        epg = (try? await XtreamService(profile: profile).epg(streamID: streamID)) ?? []
    }

    private func openCatchup(_ entry: EPGEntry) {
        guard let streamID = item.streamID, let profile = app.selectedProfile, profile.type == .xtream else { return }
        let minutes = max(1, Int(entry.end.timeIntervalSince(entry.start) / 60.0))
        let url = XtreamService(profile: profile).catchupURL(streamID: streamID, start: entry.start, durationMinutes: minutes)
        catchupItem = MediaItem(id: "archive-\(streamID)-\(Int(entry.start.timeIntervalSince1970))", name: entry.title, image: item.image, categoryID: item.categoryID, streamID: streamID, seriesID: nil, containerExtension: "ts", kind: .catchup, streamURL: url, description: entry.description, rating: nil, year: nil, duration: "\(minutes) min")
    }
}

private struct SearchView: View {
    @EnvironmentObject var app: AppModel
    @State private var query = ""
    @State private var results: [MediaItem] = []
    var body: some View {
        NavigationStack {
            List(results) { item in NavigationLink(value: item) { MediaRow(item: item) } }
                .navigationTitle("Pesquisa Global")
                .searchable(text: $query, prompt: "Canal, filme ou série")
                .onSubmit(of: .search) { Task { await search() } }
                .navigationDestination(for: MediaItem.self) { item in MediaDetailView(item: item) }
        }
    }
    private func search() async {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty, let profile = app.selectedProfile else { return }
        var all: [MediaItem] = []
        if profile.type == .xtream {
            let service = XtreamService(profile: profile)
            for kind in [MediaItem.Kind.live, .movie, .series] {
                if let items = try? await service.items(kind: kind) { all.append(contentsOf: items) }
            }
        } else {
            await app.load(kind: .live)
            all = app.items
        }
        results = all.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }
}

private struct SettingsView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var store: LocalStore
    @State private var pin = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("Conta") {
                    LabeledContent("Dispositivo", value: DeviceIdentity.shared.displayCode)
                    if app.profiles.count > 1 {
                        Picker("Lista/Servidor", selection: Binding(get: { app.selectedProfile?.id }, set: { id in app.selectedProfile = app.profiles.first { $0.id == id } })) {
                            ForEach(app.profiles) { profile in Text(profile.name).tag(Optional(profile.id)) }
                        }
                    }
                    Button("Atualizar dados do painel") { Task { await app.refreshActivation() } }
                }
                Section("Controle parental") {
                    SecureField("Novo PIN de 4 dígitos", text: $pin).keyboardType(.numberPad)
                    Button("Salvar PIN") { if pin.count == 4 { store.setPIN(pin); pin = "" } }
                }
                Section("Histórico") { Button("Limpar histórico", role: .destructive) { store.clearHistory() } }
                Section("Sobre") {
                    LabeledContent("Aplicativo", value: AppConfig.appName)
                    Text("Player de mídia. O aplicativo não fornece conteúdo.").font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle("Ajustes")
        }
    }
}
