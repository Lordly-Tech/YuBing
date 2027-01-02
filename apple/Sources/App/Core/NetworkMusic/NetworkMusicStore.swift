import Foundation
import Observation

private nonisolated struct ServiceCatalog: Sendable {
    let service: MusicService
    var tracks: [ServiceTrack] = []
    var songs: [Song] = []
    var albums: [Album] = []
    var indices: [Int: Int] = [:]
    var covers: [URL: Int] = [:]

    init(service: MusicService, records: [ServiceTrack]) {
        self.service = service
        for track in records where track.serviceID == service.id && indices[track.id] == nil {
            indices[track.id] = tracks.count
            if track.editedCover == nil, track.cover != nil, let url = track.artworkURL { covers[url] = track.id }
            tracks.append(track)
            songs.append(track.song)
        }
        albums = LibraryStore.makeAlbums(songs)
    }

    static func read(_ service: MusicService) async -> ServiceCatalog {
        let records = try? JSONDecoder().decode([ServiceTrack].self, from: Data(contentsOf: ServiceFiles.catalog(service.id)))
        var catalog = ServiceCatalog(service: service, records: records ?? [])
        // Only inspect downloaded tracks, not every track on a large NAS.
        let folders = try? FileManager.default.contentsOfDirectory(at: ServiceFiles.cache(service.id),
            includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        for folder in folders ?? [] where folder.lastPathComponent.hasPrefix("-") {
            guard let data = try? Data(contentsOf: folder.appending(path: "track.json")),
                  let cached = try? JSONDecoder().decode(LocalMusicTrack.self, from: data),
                  let index = catalog.indices[cached.id],
                  catalog.tracks[index].cacheDirectory.lastPathComponent == folder.lastPathComponent else { continue }
            catalog.tracks[index].apply(cached, fileServer: service.kind.isFileServer)
            catalog.songs[index] = catalog.tracks[index].song
        }
        if folders?.isEmpty == false { catalog.albums = LibraryStore.makeAlbums(catalog.songs) }
        return catalog
    }

    static func scan(_ service: MusicService, password: String, previous: ServiceCatalog?, limit: ServiceImportLimit?) async throws -> ServiceCatalog {
        var records: [ServiceTrack]
        if service.kind.isFileServer {
            records = try await MusicShare(service, password: password).catalog(limit: limit)
        } else {
            records = try await MusicServerAPI(service, password: password).catalog(limit: limit)
        }
        try Task.checkCancellation()
        if let previous {
            for index in records.indices {
                guard let old = previous.indices[records[index].id] else { continue }
                let cached = previous.tracks[old]
                if records[index].revision == cached.revision, records[index].ext == cached.ext {
                    if service.kind.isFileServer && cached.fileRevision != nil { records[index] = cached }
                    records[index].artFile = cached.artFile
                    records[index].info = cached.info ?? records[index].info
                }
                if cached.edited == true, cached.writtenToFile != true || cached.fileRevision == records[index].fileRevision {
                    records[index].setTags(cached.editableMetadata, coverName: cached.editedCover,
                                           written: cached.writtenToFile == true)
                }
            }
        }
        return ServiceCatalog(service: service, records: records)
    }

    func save() async throws {
        try FileManager.default.createDirectory(at: ServiceFiles.root, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(tracks)
        try Task.checkCancellation()
        try data.write(to: ServiceFiles.catalog(service.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

@MainActor @Observable
final class NetworkMusicStore {
    static let shared = NetworkMusicStore()
    private static let servicesKey = "yubing.services.v1"
    private static let activeKey = "yubing.source.v1"
    private(set) var services: [MusicService]
    private(set) var selectedID: UUID?
    private(set) var catalogRevision = 0
    private(set) var busy = Set<UUID>()
    private var catalogs: [UUID: ServiceCatalog] = [:]
    @ObservationIgnored private var restoration: Task<Void, Never>?
    @ObservationIgnored private var clients: [UUID: MusicServerAPI] = [:]
    @ObservationIgnored private var transfers: [Int: Task<LocalMusicTrack, Error>] = [:]
    @ObservationIgnored private var images: [URL: Task<Data, Error>] = [:]

    private init() {
        let defaults = UserDefaults.standard
        let saved = defaults.data(forKey: Self.servicesKey).flatMap { try? JSONDecoder().decode([MusicService].self, from: $0) } ?? []
        services = saved
        selectedID = saved.first { $0.id.uuidString == defaults.string(forKey: Self.activeKey) }?.id
    }

    var selected: MusicService? { services.first { $0.id == selectedID } }
    var songs: [Song] { selectedID.flatMap { catalogs[$0]?.songs } ?? [] }
    var albums: [Album] { selectedID.flatMap { catalogs[$0]?.albums } ?? [] }
    var allSongs: [Song] { services.flatMap { catalogs[$0.id]?.songs ?? [] } }
    func songs(in serviceID: UUID) -> [Song] { catalogs[serviceID]?.songs ?? [] }
    func count(_ id: UUID) -> Int { catalogs[id]?.songs.count ?? 0 }
    func service(for id: Int) -> MusicService? {
        guard ServiceTrack.isRemote(id) else { return nil }
        return services.first { catalogs[$0.id]?.indices[id] != nil }
    }
    func track(for id: Int) -> ServiceTrack? {
        guard let service = service(for: id), let catalog = catalogs[service.id], let index = catalog.indices[id] else { return nil }
        return catalog.tracks[index]
    }
    func songs(for id: Int) -> [Song] {
        guard let service = service(for: id) else { return [] }
        return catalogs[service.id]?.songs ?? []
    }
    func select(_ id: UUID?) {
        selectedID = services.first { $0.id == id }?.id
        UserDefaults.standard.set(selectedID?.uuidString, forKey: Self.activeKey)
    }
    func restore() async {
        if let restoration { return await restoration.value }
        let task = Task {
            for service in services {
                let catalog = await ServiceCatalog.read(service)
                if services.contains(service), catalogs[service.id] == nil { catalogs[service.id] = catalog }
            }
        }
        restoration = task
        await task.value
    }

    var totalCount: Int { services.reduce(0) { $0 + count($1.id) } }

    func restoredCounts() async -> [UUID: Int] {
        await restore()
        return catalogs.mapValues { $0.songs.count }
    }

    func connect(_ service: MusicService, password: String, local: LocalMusicLibrary, activate: Bool = true) async throws {
        guard busy.insert(service.id).inserted else { throw ServiceError.incomplete }
        defer { busy.remove(service.id) }
        await restore()
        let limit = try await local.serviceLimit(for: service.id)
        try Task.checkCancellation()
        let catalog = try await ServiceCatalog.scan(service, password: password, previous: catalogs[service.id], limit: limit)
        try await local.commitService(id: service.id, count: catalog.songs.count) {
            try await self.save(catalog, password: password, activate: activate)
        }
    }

    private func save(_ catalog: ServiceCatalog, password: String, activate: Bool) async throws {
        let service = catalog.service
        try Task.checkCancellation()
        let old = try? MusicCredentials.password(service.id)
        try MusicCredentials.save(password, for: service.id)
        do { try await catalog.save() } catch {
            if let old { try? MusicCredentials.save(old, for: service.id) }
            else { try? MusicCredentials.delete(service.id) }
            throw error
        }
        if let index = services.firstIndex(where: { $0.id == service.id }) {
            let previous = services[index]
            if previous.identity != service.identity { invalidate(service.id) }
            services[index] = service
        } else {
            services.append(service)
        }
        clients[service.id] = nil
        catalogs[service.id] = catalog
        UserDefaults.standard.set(try JSONEncoder().encode(services), forKey: Self.servicesKey)
        if activate { select(service.id) }
        catalogRevision += 1
    }

    func refresh(_ service: MusicService, local: LocalMusicLibrary) async throws {
        guard services.contains(service), !busy.contains(service.id) else { return }
        try await connect(service, password: MusicCredentials.password(service.id), local: local, activate: false)
    }

    func remove(_ service: MusicService) throws {
        guard !busy.contains(service.id) else { throw ServiceError.incomplete }
        try MusicCredentials.delete(service.id)
        if selectedID == service.id { select(nil) }
        invalidate(service.id)
        clients[service.id] = nil
        catalogs[service.id] = nil
        services.removeAll { $0.id == service.id }
        catalogRevision += 1
        UserDefaults.standard.set(try JSONEncoder().encode(services), forKey: Self.servicesKey)
        try? FileManager.default.removeItem(at: ServiceFiles.catalog(service.id))
    }

    private func invalidate(_ id: UUID) {
        for (key, task) in transfers where catalogs[id]?.indices[key] != nil { task.cancel() }
        for (key, task) in images where catalogs[id]?.covers[key] != nil { task.cancel() }
        try? FileManager.default.removeItem(at: ServiceFiles.cache(id))
        try? FileManager.default.removeItem(at: ServiceFiles.edits(id))
    }

    private func client(_ service: MusicService, password: String) -> MusicServerAPI? {
        guard !service.kind.isFileServer else { return nil }
        if let existing = clients[service.id] { return existing }
        let api = MusicServerAPI(service, password: password)
        clients[service.id] = api
        return api
    }

    func artwork(at url: URL) async throws -> Data {
        if let task = images[url] { return try await task.value }
        guard let id = catalogs.values.lazy.compactMap({ $0.covers[url] }).first,
              let track = track(for: id), let service = service(for: id) else { throw ServiceError.disconnected }
        let password = try MusicCredentials.password(service.id)
        let api = client(service, password: password)
        let task = Task { try await ServiceMedia.artwork(track, at: url, service: service, password: password, api: api) }
        images[url] = task
        defer { images[url] = nil }
        do { return try await task.value }
        catch ServiceError.authentication { clients[service.id] = nil; throw ServiceError.authentication }
    }

    func editingTrack(_ id: Int) async throws -> ServiceTrack {
        guard let service = service(for: id) else { throw ServiceError.disconnected }
        if service.kind.isFileServer, track(for: id)?.edited != true {
            _ = try await prepare(id)
        }
        guard let track = track(for: id) else { throw ServiceError.disconnected }
        return track
    }

    func updateMetadata(_ value: LocalMusicTrack, original: ServiceTrack, artwork: Data?, writeFile: Bool) async throws {
        let id = value.id
        guard let service = service(for: id), let current = track(for: id), current.id == original.id,
              current.revision == original.revision, current.song == original.song else { throw TagWriteError.changed }
        guard busy.insert(service.id).inserted else { throw ServiceError.incomplete }
        defer { busy.remove(service.id) }
        let password: String?
        if writeFile {
            guard service.kind.isFileServer else { throw CocoaError(.fileWriteNoPermission) }
            _ = try await prepare(id)
            password = try MusicCredentials.password(service.id)
        } else { password = nil }
        let result = try await ServiceMedia.edit(current, value: value, artwork: artwork,
                                                 service: service, writePassword: password)
        guard var snapshot = catalogs[service.id], let index = snapshot.indices[id] else { throw ServiceError.disconnected }
        snapshot.tracks[index] = result
        try await snapshot.save()
        // Other tracks can finish loading while the catalog is being saved.
        catalogs[service.id]?.tracks[index] = result
        catalogs[service.id]?.songs[index] = result.song
        if let songs = catalogs[service.id]?.songs {
            let albums = await Task.detached(priority: .utility) { LibraryStore.makeAlbums(songs) }.value
            if catalogs[service.id]?.songs == songs { catalogs[service.id]?.albums = albums }
        }
        catalogRevision += 1
    }

    // The player, lyrics and AutoMix can request the same original concurrently.
    func prepare(_ id: Int) async throws -> LocalMusicTrack {
        if let existing = transfers[id] { return try await existing.value }
        guard let track = track(for: id), let service = service(for: id) else { throw ServiceError.disconnected }
        let password = try MusicCredentials.password(service.id)
        let api = client(service, password: password)
        let task = Task {
            let metadata = try await ServiceMedia.fetch(track, service: service, password: password, api: api)
            try Task.checkCancellation()
            try await self.apply(metadata, to: track, service: service)
            return metadata
        }
        transfers[id] = task
        defer { transfers[id] = nil }
        do { return try await task.value }
        catch ServiceError.authentication { clients[service.id] = nil; throw ServiceError.authentication }
    }

    private func apply(_ metadata: LocalMusicTrack, to track: ServiceTrack, service: MusicService) async throws {
        let id = track.id
        guard let index = catalogs[service.id]?.indices[id], var updated = self.track(for: id),
              updated.cacheDirectory == track.cacheDirectory else { throw ServiceError.disconnected }
        updated.apply(metadata, fileServer: service.kind.isFileServer)
        let song = updated.song
        let changed = catalogs[service.id]?.songs[index] != song
        if changed || updated.info != track.info || updated.artFile != track.artFile {
            catalogs[service.id]?.tracks[index] = updated
            catalogs[service.id]?.songs[index] = song
        }
        if changed, let songs = catalogs[service.id]?.songs {
            let albums = await Task.detached(priority: .utility) { LibraryStore.makeAlbums(songs) }.value
            if catalogs[service.id]?.songs == songs { catalogs[service.id]?.albums = albums }
        }
    }
}
