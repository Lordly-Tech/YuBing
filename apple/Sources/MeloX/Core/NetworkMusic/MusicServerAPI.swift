import CryptoKit
import Foundation

// Only opaque record IDs are persisted. Signed Navidrome URLs and fnOS
// login cookies are created in memory for the current account.
actor MusicServerAPI {
    private typealias Object = [String: Any]
    private let service: MusicService
    private let password: String
    private let http: ServiceHTTP
    private var musicToken: String?
    private var signingIn: Task<String, Error>?

    init(_ service: MusicService, password: String) {
        self.service = service
        self.password = password
        http = ServiceHTTP(service, password: password)
    }

    private func navidrome(_ endpoint: String, _ params: [String: String]) throws -> URLRequest {
        let salt = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        // Subsonic 1.16.1 token authentication requires MD5(password + salt).
        let token = Insecure.MD5.hash(data: Data((password + salt).utf8)).map { String(format: "%02x", $0) }.joined()
        let auth = ["u": service.username, "t": token, "s": salt, "v": "1.16.1", "c": "YuBing", "f": "json"]
        return try http.request("rest/\(endpoint).view", auth.merging(params) { old, _ in old })
    }

    private func subsonicResponse(_ endpoint: String, _ params: [String: String] = [:]) async throws -> Object {
        let data = try await http.data(navidrome(endpoint, params))
        guard let json = try JSONSerialization.jsonObject(with: data) as? Object,
              let body = json["subsonic-response"] as? Object else { throw ServiceError.response }
        guard body["status"] as? String == "ok" else {
            let code = (body["error"] as? Object)?["code"] as? Int ?? 0
            if (40...50).contains(code) { throw ServiceError.authentication }
            throw ServiceError.response
        }
        return body
    }

    private func fnLogin() async throws -> String {
        if let musicToken { return musicToken }
        if let signingIn { return try await signingIn.value }
        let task = Task { [service, password, http] () throws -> String in
            var request = try http.request("music/api/v1/user/password-login")
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let digest = SHA256.hash(data: Data(password.utf8)).map { String(format: "%02x", $0) }.joined()
            request.httpBody = try JSONEncoder().encode(["username": service.username, "password": digest,
                "deviceId": service.id.uuidString.replacingOccurrences(of: "-", with: "").lowercased()])
            let response = try await http.data(request)
            guard let result = try JSONSerialization.jsonObject(with: response) as? Object,
                  let code = result["code"] as? Int else { throw ServiceError.response }
            guard code == 0, let body = result["data"] as? Object,
                  let token = body["userToken"] as? String, !token.isEmpty,
                  let encoded = token.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~")))
            else { throw ServiceError.authentication }
            return encoded
        }
        signingIn = task
        defer { signingIn = nil }
        let result = try await task.value
        musicToken = result
        return result
    }

    private func fnRequest(_ path: String, _ params: [String: String]) async throws -> URLRequest {
        let token = try await fnLogin()
        var request = try http.request("music/api/v1/" + path, params)
        request.setValue("music-token=\(token)", forHTTPHeaderField: "Cookie")
        return request
    }

    private func fnTracks(_ page: Int) async throws -> (songs: [Object], total: Int?) {
        let request = try await fnRequest("track/list", ["page": String(page), "size": "200", "sort": "createdAt,desc"])
        let data = try await http.data(request)
        guard let result = try JSONSerialization.jsonObject(with: data) as? Object,
              let code = result["code"] as? Int else { throw ServiceError.response }
        if [401, 99999, 120001].contains(code) { throw ServiceError.authentication }
        guard code == 0, let body = result["data"] as? Object,
              let rows = body["list"] as? [Object] else { throw ServiceError.response }
        return (rows, body["total"] as? Int)
    }

    func catalog(limit: ServiceImportLimit? = nil) async throws -> [ServiceTrack] {
        var tracks: [ServiceTrack] = []
        var seen = Set<String>()
        var offset = 0
        let nav = service.kind == .navidrome
        if nav { _ = try await subsonicResponse("ping") }
        for page in 1...10_000 {
            try Task.checkCancellation()
            let rows: [Object]
            var total: Int?
            if nav {
                let body = try await subsonicResponse("search3", ["query": "", "songCount": "200", "songOffset": String(offset),
                                                                  "albumCount": "0", "artistCount": "0"])
                guard let results = body["searchResult3"] as? Object else { throw ServiceError.response }
                rows = results["song"] as? [Object] ?? []
            } else {
                let result = try await fnTracks(page)
                rows = result.songs
                total = result.total
            }
            if rows.isEmpty { return tracks }
            let before = seen.count
            for row in rows {
                guard let key = row[nav ? "id" : "guid"] as? String, !key.isEmpty, seen.insert(key).inserted else { continue }
                if row["isAudioFileDeleted"] as? Bool == true || row["audioFileDeleted"] as? Bool == true
                    || row["accessStatus"] as? Int == 3 || row["accessStatus"] as? String == "3" { continue }
                let audio = row["audioSpec"] as? Object
                let file = (audio?["path"] ?? row["path"]) as? String ?? ""
                let raw = (nav ? row["suffix"] : audio?["format"]) as? String ?? ""
                let suffix = (file as NSString).pathExtension.lowercased()
                let ext = LocalMusicLibrary.audioExtensions.contains(suffix) ? suffix : raw.lowercased()
                guard LocalMusicLibrary.audioExtensions.contains(ext) else { continue }
                let album = row["album"] as? Object
                let artists = (row["artists"] as? [Object])?.compactMap { $0["name"] as? String }.joined(separator: ", ")
                let duration = (row["duration"] as? NSNumber)?.doubleValue ?? 0
                guard duration.isFinite else { continue }
                let size = (audio?["size"] ?? row["size"]) as? NSNumber
                let stamp = (row["updatedAt"] ?? row["created"]) as? String ?? ""
                let cover: Any? = nav ? row["coverArt"] : (row["coverId"] ?? album?["coverId"])
                let albumName = (row["album"] as? String) ?? (album?["name"] as? String)
                let trackNo = (row["track"] as? Int) ?? (row["trackNumber"] as? Int)
                let milliseconds = Int(min(max(duration * (nav ? 1000 : 1), 0), 31_536_000_000))
                var track = ServiceTrack(service: service, key: key, ext: ext, revision: "\(size?.int64Value ?? 0):\(stamp)",
                    title: row["title"] as? String ?? (file as NSString).lastPathComponent,
                    artist: row["artist"] as? String ?? artists, album: albumName,
                    albumArtist: row["albumArtist"] as? String, trackNumber: trackNo,
                    durationMS: milliseconds,
                    cover: cover as? String ?? (cover as? NSNumber)?.stringValue)
                let rate = (row["samplingRate"] ?? audio?["sampleRate"]) as? Int
                let depth = (row["bitDepth"] ?? audio?["bitDepth"]) as? Int
                if rate != nil || depth != nil {
                    track.info = LocalAudioInfo(sampleRate: rate, bitDepth: depth, bitrate: nil,
                        isDSD: LocalAudioDecoder.dsdExtensions.contains(ext),
                        isLossless: TrackAudioDetails.losslessHint(for: ext))
                }
                try limit?.check(tracks.count + 1)
                tracks.append(track)
            }
            guard seen.count > before else { throw ServiceError.incomplete }
            offset += rows.count
            if let total, total > 0, offset >= total { return tracks }
            if offset > 200_000 { throw ServiceError.tooLarge }
        }
        throw ServiceError.tooLarge
    }

    func download(_ id: String, to url: URL) async throws {
        if service.kind == .navidrome {
            try await http.download(navidrome("stream", ["id": id, "format": "raw"]), to: url)
        } else {
            let request = try await fnRequest("track/stream", ["guid": id])
            try await http.download(request, to: url)
        }
    }

    func artwork(_ id: String) async throws -> Data {
        let request: URLRequest
        if service.kind == .navidrome {
            request = try navidrome("getCoverArt", ["id": id, "size": "600"])
        } else {
            request = try await fnRequest("static/cover", ["coverId": id, "size": "600"])
        }
        return try await http.data(request, limit: 8 * 1024 * 1024)
    }
}
