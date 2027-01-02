import Foundation
import Observation

nonisolated struct NearbyMusicService: Identifiable, Equatable {
    let kind: MusicServiceKind
    let name: String
    let url: URL
    var id: String { kind.rawValue + "|" + url.absoluteString }

    static func resolve(type: String, name: String, host: String, port: Int, txt: [String: String]) -> Self? {
        let type = type.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let host = host.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        guard !host.isEmpty, (1...65535).contains(port),
              !host.contains(where: { "/@?#:%\\".contains($0) || $0.isWhitespace }) else { return nil }
        let identity = ([name, host] + ["product", "model", "server", "app", "path"].compactMap { txt[$0] })
            .joined(separator: " ").lowercased()
        let feiniu = ["fnos", "feiniu", "飞牛"].contains { identity.contains($0) }
        let kind: MusicServiceKind
        switch type {
        case "_smb._tcp": kind = .smb
        case "_webdav._tcp", "_webdavs._tcp": kind = feiniu ? .fnDrive : .webDAV
        case "_navidrome._tcp", "_subsonic._tcp": kind = .navidrome
        case "_http._tcp", "_https._tcp":
            if identity.contains("navidrome") { kind = .navidrome }
            else if identity.contains("webdav") { kind = feiniu ? .fnDrive : .webDAV }
            else if feiniu { kind = .fnMusic }
            else { return nil }
        default: return nil
        }
        let secure = type == "_webdavs._tcp" || type == "_https._tcp" || txt["tls"] == "1"
        var components = URLComponents()
        components.scheme = kind == .smb ? "smb" : (secure ? "https" : "http")
        components.host = host
        components.port = port
        if kind != .smb, let path = txt["path"], path.hasPrefix("/"), !path.hasPrefix("//"),
           !path.contains("?"), !path.contains("#"), let decoded = path.removingPercentEncoding,
           decoded.split(separator: "/").allSatisfy({ MusicService.validName(String($0)) }) {
            components.path = decoded
        }
        guard let url = components.url else { return nil }
        return Self(kind: kind, name: name, url: url)
    }
}

// Bonjour callbacks arrive on the main run loop where browsing starts. Never
// authenticate or enumerate a share until the user confirms a connection.
@MainActor @Observable
final class MusicServiceDiscovery: NSObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    private(set) var results: [NearbyMusicService] = []
    private(set) var denied = false
    private(set) var searching = false
    @ObservationIgnored private var browsers = [NetServiceBrowser]()
    @ObservationIgnored private var resolving = [String: NetService]()
    @ObservationIgnored private var found = [String: NearbyMusicService]()
    @ObservationIgnored private var timeout: Task<Void, Never>?

    func start() {
        stop()
        results = []
        denied = false
        #if DEBUG
        if let simulated = SimulatorMusicFixture.simulatedService {
            results = [simulated]
            return
        }
        #endif
        searching = true
        let types = Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") as? [String] ?? []
        for type in types {
            let browser = NetServiceBrowser()
            browser.delegate = self
            browsers.append(browser)
            browser.searchForServices(ofType: type + ".", inDomain: "local.")
        }
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            self?.searching = false
        }
    }

    func stop() {
        timeout?.cancel()
        for browser in browsers { browser.delegate = nil; browser.stop() }
        browsers.removeAll()
        for service in resolving.values { service.delegate = nil; service.stop() }
        resolving.removeAll()
        found.removeAll()
        searching = false
    }

    private func key(_ service: NetService) -> String { service.type + "|" + service.name }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        let id = key(service)
        guard resolving[id] == nil, resolving.count < 256 else { return }
        resolving[id] = service
        service.delegate = self
        service.resolve(withTimeout: 5)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        let id = key(service)
        if let old = resolving.removeValue(forKey: id) { old.delegate = nil; old.stop() }
        found[id] = nil
        publish()
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        if errorDict.values.contains(where: { $0.intValue == -65570 }) { denied = true }
        searching = false
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        if resolving[key(sender)] === sender { resolving[key(sender)] = nil }
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        let id = key(sender)
        guard resolving[id] === sender, let host = sender.hostName else { return }
        var txt = [String: String]()
        if let data = sender.txtRecordData() {
            for (name, value) in NetService.dictionary(fromTXTRecord: data) {
                txt[name.lowercased()] = String(data: value, encoding: .utf8)
            }
        }
        found[id] = NearbyMusicService.resolve(type: sender.type, name: sender.name, host: host, port: sender.port, txt: txt)
        publish()
    }

    private func publish() {
        var ids = Set<String>()
        results = found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .filter { ids.insert($0.id).inserted }
    }
}
