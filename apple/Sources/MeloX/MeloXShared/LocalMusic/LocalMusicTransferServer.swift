import Foundation
import Network
import Darwin
import Observation

@MainActor
@Observable
final class LocalMusicTransferServer {
    private(set) var address: String?
    private(set) var status = ""
    private(set) var isRunning = false
    private(set) var importedCount = 0

    var showsHistory = false
    private let history: TransferHistory
    private let library: LocalMusicLibrary
    private var sessionID = UUID().uuidString.lowercased()
    private(set) var failed = false
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private let uploadDirectory: URL
    private var listener: NWListener?
    private var inFlight = Set<URL>()
    private var isFinishing = false
    private var activeUploads = 0

    init(library: LocalMusicLibrary, history: TransferHistory) {
        self.history = history
        self.library = library
        uploadDirectory = FileManager.default.temporaryDirectory
            .appending(path: "YuBing-WiFi-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    func start() {
        guard listener == nil else { return }
        guard activeUploads == 0, !isFinishing else {
            status = TransferError.uploadsStillRunning.localizedDescription
            return
        }
        do {
            sessionID = UUID().uuidString.lowercased()
            failed = false
            status = L10n.string("ui.local_music.wifi.waiting")
            importedCount = 0
            isFinishing = false
            try FileManager.default.createDirectory(at: uploadDirectory, withIntermediateDirectories: true)
            let parameters = NWParameters.tcp
            parameters.requiredInterfaceType = .wifi
            let listener = try NWListener(using: parameters)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                Task { @MainActor [weak self] in
                    guard let self, let listener, self.listener === listener else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        if let port = self.listener?.port?.rawValue, let ip = Self.wifiIPv4Address() {
                            self.address = "http://\(ip):\(port)"
                            self.status = ""
                        } else {
                            self.failed = true
                            self.status = L10n.string("ui.local_music.wifi.unavailable")
                            self.stop()
                        }
                    case .waiting(let error), .failed(let error):
                        self.failed = true
                        self.status = error.localizedDescription
                        self.stop()
                    case .cancelled:
                        self.isRunning = false
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor [weak self] in
                    await self?.handle(connection)
                }
            }
            self.listener = listener
            listener.start(queue: .main)
        } catch {
            failed = true
            status = error.localizedDescription
        }
    }

    func stop() {
        sessionID = UUID().uuidString.lowercased()
        listener?.cancel()
        listener = nil
        for connection in connections.values { connection.cancel() }
        connections.removeAll()
        address = nil
        isRunning = false
        if !isFinishing { try? FileManager.default.removeItem(at: uploadDirectory) }
    }

    private func handle(_ connection: NWConnection) async {
        guard isRunning, connections.count < 32 else { connection.cancel(); return }
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        let generation = sessionID
        connection.start(queue: .main)
        defer { connections[id] = nil; connection.cancel() }
        do {
            let request = try await readRequest(connection)
            guard generation == sessionID, let address, "http://\(request.host)" == address,
                  request.origin == nil || request.origin == address else {
                try await respond(connection, status: 400, body: "Invalid address", contentType: "text/plain")
                return
            }
            if request.method == "GET", request.path == "/" {
                guard let url = Bundle.main.url(forResource: "WiFiTransfer", withExtension: "html") else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let page = try String(contentsOf: url, encoding: .utf8)
                    .replacingOccurrences(of: "__SESSION__", with: sessionID)
                    .replacingOccurrences(of: "__BATCH__", with: UUID().uuidString)
                    .replacingOccurrences(of: "__FORMATS__", with: LocalMusicLibrary.audioExtensions.sorted().joined(separator: ","))
                try await respond(connection, status: 200, body: page, contentType: "text/html; charset=utf-8")
                return
            }
            // A fresh page gets its own staging area. Cross-origin forms cannot set the session header.
            if request.method == "POST", request.session == sessionID, let batch = request.batch {
                let directory = uploadDirectory.appending(path: batch.uuidString, directoryHint: .isDirectory)
                if request.path == "/upload" {
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    try await receiveUpload(connection, request: request, directory: directory)
                    return
                }
                if request.path == "/finish" {
                    try await finishUploads(connection, directory: directory)
                    return
                }
            }
            try await respond(connection, status: 404, body: "Not found", contentType: "text/plain; charset=utf-8")
        } catch is CancellationError {
            return
        } catch {
            guard generation == sessionID else { return }
            failed = true
            status = error.localizedDescription
            try? await respond(connection, status: 400, body: error.localizedDescription, contentType: "text/plain; charset=utf-8")
        }
    }

    private func receiveUpload(_ connection: NWConnection, request: TransferRequest, directory: URL) async throws {
        guard !isFinishing else { throw TransferError.importAlreadyRunning }
        guard let name = request.query["name"],
              !name.isEmpty, !name.hasPrefix("."), !name.contains("\0"),
              name == URL(fileURLWithPath: name).lastPathComponent,
              !name.contains("/"), !name.contains("\\") else {
            throw TransferError.invalidFilename
        }
        let ext = URL(fileURLWithPath: name).pathExtension.lowercased()
        guard LocalMusicLibrary.audioExtensions.contains(ext)
                || ["lrc", "yrc", "ttml", "txt"].contains(ext) else {
            throw TransferError.unsupportedFile
        }
        guard request.contentLength > 0, request.contentLength <= 20_000_000_000 else {
            throw TransferError.invalidLength
        }
        let values = try uploadDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values.volumeAvailableCapacityForImportantUsage,
           available < request.contentLength {
            throw TransferError.insufficientSpace
        }

        let destination = directory.appending(component: name)
        guard inFlight.insert(destination).inserted else { throw TransferError.duplicateFile(name) }
        let temporary = directory.appending(path: ".upload-\(UUID().uuidString)")
        activeUploads += 1
        defer {
            activeUploads -= 1
            inFlight.remove(destination)
            try? FileManager.default.removeItem(at: temporary)
        }
        let output = try TransferFileWriter(url: temporary)
        do {
            var remaining = request.contentLength
            if !request.initialBody.isEmpty {
                let first = request.initialBody.prefix(remaining)
                try await output.write(Data(first))
                remaining -= first.count
            }
            while remaining > 0 {
                let data = try await receive(connection, maximumLength: min(65_536, remaining))
                guard !data.isEmpty else { throw TransferError.incompleteUpload }
                let chunk = Data(data.prefix(remaining))
                try await output.write(chunk)
                remaining -= chunk.count
            }
            try await output.finish()
        } catch {
            try? await output.finish()
            throw error
        }
        guard request.session == sessionID else { throw CancellationError() }
        // A retry replaces only this browser's staged copy, never an imported song.
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
        } else { try FileManager.default.moveItem(at: temporary, to: destination) }
        failed = false
        status = L10n.format("ui.local_music.wifi.received", name)
        try await respond(connection, status: 200, body: "OK", contentType: "text/plain")
    }

    private func finishUploads(_ connection: NWConnection, directory: URL) async throws {
        let generation = sessionID
        guard !isFinishing else { throw TransferError.importAlreadyRunning }
        guard !inFlight.contains(where: { $0.deletingLastPathComponent().path == directory.path }) else {
            throw TransferError.uploadsStillRunning
        }
        isFinishing = true
        defer {
            isFinishing = false
            if generation != sessionID { try? FileManager.default.removeItem(at: uploadDirectory) }
        }
        let files = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        let audioFiles = files.filter {
            LocalMusicLibrary.audioExtensions.contains($0.pathExtension.lowercased())
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        let pending = audioFiles
        let jobs = history.enqueue(.wifi, pending.map(\.lastPathComponent))
        if !jobs.isEmpty { showsHistory = true }
        var firstError: Error?
        for (file, job) in zip(pending, jobs) {
            history.update(job, .preparing)
            do {
                try await library.importFile(file)
                try? FileManager.default.removeItem(at: file)
                importedCount += 1
                history.update(job, .completed)
            } catch {
                history.update(job, .failed, detail: error.localizedDescription)
                if firstError == nil { firstError = error }
            }
        }
        guard generation == sessionID else { throw CancellationError() }
        if let firstError { throw firstError }
        try? FileManager.default.removeItem(at: directory)
        failed = false
        status = L10n.format("ui.local_music.wifi.imported", importedCount)
        try await respond(connection, status: 200, body: "OK", contentType: "text/plain")
    }

    private func readRequest(_ connection: NWConnection) async throws -> TransferRequest {
        var data = Data()
        while data.range(of: Data("\r\n\r\n".utf8)) == nil {
            guard data.count < 16_384 else { throw TransferError.headersTooLarge }
            let chunk = try await receive(connection, maximumLength: 4_096)
            guard !chunk.isEmpty else { throw CancellationError() }
            data.append(chunk)
        }
        guard let boundary = data.range(of: Data("\r\n\r\n".utf8)) else {
            throw TransferError.invalidRequest
        }
        let headerData = data[..<boundary.lowerBound]
        guard let headers = String(data: headerData, encoding: .utf8) else {
            throw TransferError.invalidRequest
        }
        let lines = headers.components(separatedBy: "\r\n")
        guard let firstLine = lines.first else { throw TransferError.invalidRequest }
        let requestParts = firstLine.split(separator: " ")
        guard requestParts.count >= 2 else { throw TransferError.invalidRequest }
        let method = String(requestParts[0])
        let target = String(requestParts[1])
        guard let components = URLComponents(string: "http://localhost\(target)") else {
            throw TransferError.invalidRequest
        }
        let fields = Dictionary(lines.dropFirst().compactMap { line -> (String, String)? in
            guard let colon = line.firstIndex(of: ":") else { return nil }
            return (line[..<colon].lowercased(), line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }, uniquingKeysWith: { first, _ in first })
        let length = Int(fields["content-length"] ?? "0") ?? 0
        return TransferRequest(
            host: fields["host"] ?? "",
            origin: fields["origin"],
            session: fields["x-yubing-session"],
            batch: fields["x-yubing-batch"].flatMap { UUID(uuidString: $0) },
            method: method,
            path: components.path,
            query: Dictionary(components.queryItems?.map { ($0.name, $0.value ?? "") } ?? [], uniquingKeysWith: { _, last in last }),
            contentLength: length,
            initialBody: Data(data[boundary.upperBound...])
        )
    }

    private func receive(_ connection: NWConnection, maximumLength: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            connection.receive(minimumIncompleteLength: 1, maximumLength: maximumLength) { data, _, isComplete, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if isComplete {
                    continuation.resume(returning: Data())
                } else {
                    continuation.resume(throwing: TransferError.incompleteUpload)
                }
            }
        }
    }

    private func respond(_ connection: NWConnection, status: Int, body: String, contentType: String) async throws {
        let payload = Data(body.utf8)
        let reason = status == 200 ? "OK" : status == 400 ? "Bad Request" : "Not Found"
        var response = Data("HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(contentType)\r\nContent-Length: \(payload.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Frame-Options: DENY\r\nX-Content-Type-Options: nosniff\r\nContent-Security-Policy: default-src 'none'; connect-src 'self'; img-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'\r\nConnection: close\r\n\r\n".utf8)
        response.append(payload)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: response, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            })
        }
    }

    private static func wifiIPv4Address() -> String? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return nil }
        defer { freeifaddrs(addresses) }
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let item = current {
            let interface = item.pointee
            if let name = interface.ifa_name, String(cString: name) == "en0",
               let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let result = getnameinfo(
                    address,
                    socklen_t(address.pointee.sa_len),
                    &host,
                    socklen_t(host.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                if result == 0 { return String(cString: host) }
            }
            current = interface.ifa_next
        }
        return nil
    }

}

private struct TransferRequest {
    let host: String
    let origin: String?
    let session: String?
    let batch: UUID?
    let method: String
    let path: String
    let query: [String: String]
    let contentLength: Int
    let initialBody: Data
}

private enum TransferError: LocalizedError {
    case invalidFilename, unsupportedFile, invalidLength, insufficientSpace
    case incompleteUpload, headersTooLarge, invalidRequest
    case importAlreadyRunning
    case uploadsStillRunning
    case duplicateFile(String)

    var errorDescription: String? {
        switch self {
        case .invalidFilename: "文件名无效。"
        case .unsupportedFile: "不支持此文件格式。"
        case .invalidLength: "文件大小无效。"
        case .insufficientSpace: "设备剩余空间不足。"
        case .incompleteUpload: "文件传输中断。"
        case .headersTooLarge: "请求信息过长。"
        case .invalidRequest: "请求格式无效。"
        case .importAlreadyRunning: "正在导入，请稍后重试。"
        case .uploadsStillRunning: "还有文件正在传输，请等传输完成后再导入。"
        case .duplicateFile(let name): "文件名重复：\(name)"
        }
    }
}

private actor TransferFileWriter {
    private let handle: FileHandle

    init(url: URL) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
    }

    func write(_ data: Data) throws {
        try handle.write(contentsOf: data)
    }

    func finish() throws {
        try handle.synchronize()
        try handle.close()
    }
}

