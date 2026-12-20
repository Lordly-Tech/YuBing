import Combine
import Foundation
import WatchConnectivity

@MainActor
final class WatchConnectivityStore: NSObject, ObservableObject {
    @Published private(set) var snapshot = WatchMusicSnapshot.empty
    @Published private(set) var isPhoneReachable = false
    @Published private(set) var message: String?

    func activate() {
        guard WCSession.isSupported() else {
            message = "此 Apple Watch 不支持与 iPhone 连接。"
            return
        }
        let session = WCSession.default
        session.delegate = self
        isPhoneReachable = session.isReachable
        apply(session.receivedApplicationContext)
        if session.activationState == .notActivated {
            session.activate()
        }
    }

    func send(_ command: WatchMusicCommand) {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            message = "请让鱼饼在已连接的 iPhone 上运行。"
            return
        }
        guard let data = try? JSONEncoder().encode(command) else { return }
        session.sendMessage(
            ["watchMusicCommand": data],
            replyHandler: nil
        ) { [weak self] error in
            Task { @MainActor in self?.message = error.localizedDescription }
        }
    }

    private func apply(_ context: [String: Any]) {
        guard let data = context["watchMusicSnapshot"] as? Data,
              let value = try? JSONDecoder().decode(WatchMusicSnapshot.self, from: data) else { return }
        snapshot = value
        message = nil
    }
}

extension WatchConnectivityStore: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor [weak self] in
            self?.isPhoneReachable = session.isReachable
            self?.apply(session.receivedApplicationContext)
            self?.message = error?.localizedDescription
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in
            self?.isPhoneReachable = session.isReachable
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        Task { @MainActor [weak self] in self?.apply(applicationContext) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor [weak self] in self?.apply(message) }
    }
}
