import Foundation
internal import Combine

/// Owns network transports and routes live state to Web and Multipeer outputs.
final class LiveOutputService: ObservableObject {
    let multipeerManager = MultipeerManager()
    let webServer = WebTeleprompterServer()
    private var cancellables = Set<AnyCancellable>()
    private var appRole: AppRole?
    var onReceivedState: ((LiveSyncState) -> Void)?
    var onReceivedLegacyText: ((String) -> Void)?

    init() {
        multipeerManager.onReceivedData = { [weak self] data in self?.receive(data) }
        multipeerManager.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)
        webServer.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)
    }

    func setRole(_ role: AppRole) {
        appRole = role
        multipeerManager.startConnection(role: role == .broadcaster ? .broadcaster : .receiver)
    }

    func leaveRole() {
        appRole = nil
        multipeerManager.stopAll()
    }

    func setBroadcasting(_ enabled: Bool) {
        if enabled { multipeerManager.startConnection(role: .broadcaster) }
        else { multipeerManager.stopAll() }
    }

    func publish(_ state: LiveSyncState) {
        webServer.publish(state)
        guard appRole == .broadcaster || multipeerManager.connectionRole == .broadcaster else { return }
        multipeerManager.send(state: state)
    }

    func startWebTeleprompter(with state: LiveSyncState) { webServer.start(initialState: state) }
    func stopWebTeleprompter() { webServer.stop() }

    private func receive(_ data: Data) {
        if let state = try? JSONDecoder().decode(LiveSyncState.self, from: data) {
            onReceivedState?(state)
        } else if let text = String(data: data, encoding: .utf8) {
            onReceivedLegacyText?(text)
        }
    }
}
