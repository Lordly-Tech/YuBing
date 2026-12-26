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
    private(set) var pairingCode = ""
    private(set) var failed = false
    var directLink: String? { address.map { "\($0)/\(sessionID)" } }
    private var attempts = 0
    private var retryAfter = Date.distantPast
    private let uploadDirectory: URL
    private var listener: NWListener?
    private var receivedNames = Set<String>()
    private var importedNames = Set<String>()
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
        guard activeUploads == 0 else {
            status = TransferError.uploadsStillRunning.localizedDescription
            return
        }
        do {
            sessionID = UUID().uuidString.lowercased()
            pairingCode = String(Int.random(in: 100000...999999))
            attempts = 0
            retryAfter = .distantPast
            failed = false
            status = L10n.string("ui.local_music.wifi.waiting")
            receivedNames.removeAll()
            importedNames.removeAll()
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
        address = nil
        isRunning = false
        try? FileManager.default.removeItem(at: uploadDirectory)
    }

    private func handle(_ connection: NWConnection) async {
        connection.start(queue: .main)
        defer { connection.cancel() }
        do {
            let request = try await readRequest(connection)
            guard let address, "http://\(request.host)" == address else {
                try await respond(connection, status: 400, body: "Invalid address", contentType: "text/plain")
                return
            }
            if request.method == "GET", request.path == "/" {
                try await respond(connection, status: 200, body: Self.pairingPage, contentType: "text/html; charset=utf-8")
                return
            }
            if request.method == "POST", request.path == "/pair" {
                try await pair(connection, code: request.code)
                return
            }
            guard request.path == "/\(sessionID)" || request.path.hasPrefix("/\(sessionID)/") else {
                try await respond(connection, status: 404, body: "Not found", contentType: "text/plain; charset=utf-8")
                return
            }

            if request.method == "GET", request.path == "/\(sessionID)" {
                try await respond(connection, status: 200, body: Self.uploadPage, contentType: "text/html; charset=utf-8")
                return
            }

            if request.method == "POST", request.path == "/\(sessionID)/upload" {
                try await receiveUpload(connection, request: request)
                return
            }

            if request.method == "POST", request.path == "/\(sessionID)/finish" {
                try await finishUploads(connection)
                return
            }

            try await respond(connection, status: 404, body: "Not found", contentType: "text/plain; charset=utf-8")
        } catch is CancellationError {
            return
        } catch {
            failed = true
            status = error.localizedDescription
            try? await respond(connection, status: 400, body: error.localizedDescription, contentType: "text/plain; charset=utf-8")
        }
    }

    // Only the short address is public. Uploads still require the per-session URL.
    private func pair(_ connection: NWConnection, code: String?) async throws {
        let message: String
        if retryAfter > Date() {
            message = "请稍后再试。"
        } else if code == pairingCode {
            attempts = 0
            try await respond(connection, status: 200, body: "/\(sessionID)", contentType: "text/plain")
            return
        } else {
            attempts += 1
            if attempts >= 5 {
                attempts = 0
                retryAfter = Date().addingTimeInterval(30)
                message = "连接码错误，请在 30 秒后重试。"
            } else {
                message = "连接码错误，请查看鱼饼上的六位数字。"
            }
        }
        try await respond(connection, status: 400, body: message, contentType: "text/plain; charset=utf-8")
    }

    private func receiveUpload(_ connection: NWConnection, request: TransferRequest) async throws {
        guard !isFinishing else { throw TransferError.importAlreadyRunning }
        guard let name = request.query["name"],
              !name.isEmpty,
              name == URL(fileURLWithPath: name).lastPathComponent,
              !name.contains("/"), !name.contains("\\") else {
            throw TransferError.invalidFilename
        }
        let ext = URL(fileURLWithPath: name).pathExtension.lowercased()
        guard LocalMusicLibrary.audioExtensions.contains(ext)
                || ["lrc", "yrc", "ttml", "txt"].contains(ext) else {
            throw TransferError.unsupportedFile
        }
        let normalizedName = name.lowercased()
        guard !receivedNames.contains(normalizedName) else {
            throw TransferError.duplicateFile(name)
        }
        guard request.contentLength > 0, request.contentLength <= 20_000_000_000 else {
            throw TransferError.invalidLength
        }
        let values = try uploadDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values.volumeAvailableCapacityForImportantUsage,
           available < request.contentLength {
            throw TransferError.insufficientSpace
        }

        let destination = uploadDirectory.appending(path: name)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw TransferError.duplicateFile(name)
        }
        receivedNames.insert(normalizedName)
        activeUploads += 1
        var completed = false
        defer {
            activeUploads -= 1
            if !completed {
                receivedNames.remove(normalizedName)
                try? FileManager.default.removeItem(at: destination)
            }
        }
        let output = try TransferFileWriter(url: destination)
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
        completed = true
        failed = false
        status = L10n.format("ui.local_music.wifi.received", name)
        try await respond(connection, status: 200, body: "OK", contentType: "text/plain")
    }

    private func finishUploads(_ connection: NWConnection) async throws {
        guard !isFinishing else { throw TransferError.importAlreadyRunning }
        guard activeUploads == 0 else { throw TransferError.uploadsStillRunning }
        isFinishing = true
        defer { isFinishing = false }
        let files = try FileManager.default.contentsOfDirectory(
            at: uploadDirectory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        let audioFiles = files.filter {
            LocalMusicLibrary.audioExtensions.contains($0.pathExtension.lowercased())
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        let pending = audioFiles.filter { !importedNames.contains($0.lastPathComponent.lowercased()) }
        let jobs = history.enqueue(.wifi, pending.map(\.lastPathComponent))
        if !jobs.isEmpty { showsHistory = true }
        var firstError: Error?
        for (file, job) in zip(pending, jobs) {
            history.update(job, .preparing)
            do {
                try await library.importFile(file)
                importedNames.insert(file.lastPathComponent.lowercased())
                importedCount += 1
                history.update(job, .completed)
            } catch {
                history.update(job, .failed, detail: error.localizedDescription)
                if firstError == nil { firstError = error }
            }
        }
        if let firstError { throw firstError }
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
            code: fields["x-yubing-code"],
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
        var response = Data("HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(contentType)\r\nContent-Length: \(payload.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Frame-Options: DENY\r\nConnection: close\r\n\r\n".utf8)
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

    private static let pairingPage = """
    <!doctype html><html lang="zh-CN"><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>鱼饼 Wi-Fi 传输</title><style>
    body{font:17px -apple-system,BlinkMacSystemFont,sans-serif;text-align:center;margin:15vh auto;padding:20px;color:#202124}
    h1{font-size:26px}input,button{font:inherit;padding:12px 16px;border-radius:12px}
    input{width:8em;text-align:center;letter-spacing:.25em;border:1px solid #bbb}button{background:#986717;color:white;border:none}
    #error{color:#bf2820}</style><h1>鱼饼 Wi-Fi 传输</h1><form><p><label for="code">六位连接码</label></p>
    <input id="code" inputmode="numeric" pattern="[0-9]{6}" maxlength="6" required autofocus autocomplete="one-time-code">
    <button>连接</button><p id="error" role="alert"></p></form>
    <script>
    document.querySelector('form').onsubmit=async e=>{
      e.preventDefault();const error=document.querySelector('#error');error.textContent='';
      try{const r=await fetch('/pair',{method:'POST',headers:{'X-YuBing-Code':document.querySelector('#code').value}});
        const text=await r.text();if(r.ok){location.replace(text);}else{error.textContent=text;}
      }catch{error.textContent='连接失败，请检查 Wi-Fi 并重新打开传输页面。';}
    };
    </script></html>
    """

    private static let uploadPage = """
    <!doctype html><html lang="zh-CN"><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>鱼饼 Wi-Fi 传输</title><style>
    body{font:17px -apple-system,BlinkMacSystemFont,sans-serif;max-width:620px;margin:10vh auto;padding:24px;color:#202124}
    h1{font-size:28px}button,input{font:inherit}button{padding:12px 18px;border:0;border-radius:12px;background:#986717;color:white}
    #status{margin-top:20px;color:#666;white-space:pre-wrap}
    </style><h1>传输音乐到鱼饼</h1><p>音乐和同名歌词可一起上传。请保持鱼饼传输页打开。</p>
    <input id="files" type="file" multiple><p><button id="send">开始传输</button></p>
    <p><button id="finish" disabled>导入到曲库</button></p><div id="status"></div>
    <script>
    const base=location.pathname, input=document.querySelector('#files'), status=document.querySelector('#status');
    function report(text,failed=false){status.style.color=failed?'#bf2820':'#666';status.textContent=text;}
    document.querySelector('#send').onclick=async()=>{const files=[...input.files];if(!files.length)return;
      const button=document.querySelector('#send');button.disabled=true;
      try{for(const [i,file] of files.entries()){report('正在传输 '+file.name+'（'+(i+1)+'/'+files.length+'）…');
        const r=await fetch(base+'/upload?name='+encodeURIComponent(file.name),{method:'POST',body:file});
        if(!r.ok)throw new Error(await r.text()||r.statusText);}
        report('传输完成，共 '+files.length+' 个文件。');document.querySelector('#finish').disabled=false;
      }catch(error){report('传输失败：'+error.message,true);}
      finally{button.disabled=false;}};
    document.querySelector('#finish').onclick=async()=>{const button=document.querySelector('#finish');button.disabled=true;
      report('正在导入曲库…');try{const r=await fetch(base+'/finish',{method:'POST'});
        if(!r.ok)throw new Error(await r.text()||r.statusText);report('导入完成，请返回鱼饼。');
      }catch(error){report('导入失败：'+error.message,true);button.disabled=false;}};
    </script></html>
    """
}

private struct TransferRequest {
    let host: String
    let code: String?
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

