// Draws the usage panel to PNG files without opening a window, for pull request screenshots.
// Uses stand-in accounts and readings. No real accounts or Keychain items are read.
import AIMeterCore
import AppKit
import SwiftUI

final class MemorySettings: SettingsStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}

struct NoSecrets: SecretStore {
    func read(_ key: String) -> String? { nil }
    func write(_ value: String, for key: String) -> Bool { true }
}

/// Answers each read of an account with the next result in its list, then repeats the last one.
actor Script {
    private var results: [Result<Reading, ProviderError>]
    init(_ results: [Result<Reading, ProviderError>]) { self.results = results }
    func next() -> Result<Reading, ProviderError> {
        results.count > 1 ? results.removeFirst() : results[0]
    }
}

let codexReading = Reading(plan: "Plus", tanks: [
    Tank(kind: .session, title: "Session", used: 0, resetsAt: .now + 4 * 3600 + 54 * 60, duration: 5 * 3600),
    Tank(kind: .weekly, title: "Weekly", used: 0.09, resetsAt: .now + 23 * 3600 + 47 * 60, duration: 7 * 86400),
])

@MainActor
func makeStore(_ results: [Result<Reading, ProviderError>]) async -> (UsageStore, Account) {
    // A folder with no auth.json, so a watch for a new Codex login keeps waiting.
    let account = Account(kind: .codex, name: "OpenAI", credential: .cli, codexHome: "/nonexistent/codex-render")
    let repository = AccountRepository(defaults: MemorySettings(), secrets: NoSecrets(),
                                       home: URL(fileURLWithPath: "/Users/placeholder")) { _ in false }
    repository.save([account])
    let script = Script(results)
    let store = UsageStore(repository: repository, interval: .seconds(3600)) { _ in await script.next() }
    for _ in results { await store.refresh() }
    return (store, account)
}

@MainActor
func render(_ store: UsageStore, to path: String) async {
    let view = UsagePanel(store: store, updater: AppUpdater())
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, .dark)
    let host = NSHostingView(rootView: view)
    host.appearance = NSAppearance(named: .darkAqua)
    let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = host
    // Let async state and layout settle. Blocking the run loop would stop state changes arriving.
    try? await Task.sleep(for: .milliseconds(500))
    host.frame.size = host.fittingSize
    host.layoutSubtreeIfNeeded()
    let scale: CGFloat = 2
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width * scale), pixelsHigh: Int(host.bounds.height * scale),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0) else { return }
    rep.size = host.bounds.size
    host.cacheDisplay(in: host.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    print("Wrote \(path)")
}

@main
struct RenderPanel {
    @MainActor
    static func main() async {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let folder = CommandLine.arguments.dropFirst().first ?? "build/renders"

        let (expired, _) = await makeStore([.success(codexReading), .failure(.sessionExpired)])
        await render(expired, to: "\(folder)/codex-sign-in-expired.png")

        let (waiting, account) = await makeStore([.success(codexReading), .failure(.sessionExpired)])
        waiting.waitForCodexLogin(account, timeout: .seconds(600))
        await render(waiting, to: "\(folder)/codex-waiting-for-sign-in.png")
    }
}
