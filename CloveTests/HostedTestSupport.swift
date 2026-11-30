import Testing
import UIKit

/// Suspends between probes so the simulator can deliver layout, I/O and model updates.
@MainActor
func waitFor(
    _ message: String = "Condition did not become true",
    timeout: Duration = .seconds(90),
    sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: @MainActor () async throws -> Bool
) async throws {
    let deadline = ContinuousClock.now + timeout
    while true {
        let ready = try await condition()
        if ready { return }
        if ContinuousClock.now >= deadline {
            try #require(ready, Comment(rawValue: message), sourceLocation: sourceLocation)
        }
        try await Task.sleep(for: .milliseconds(10))
    }
}

/// Every test that mounts a window is a member of this suite, including its extensions.
@Suite(.serialized)
@MainActor
struct HostedPresentationTests {
    func firstSubview<V: UIView>(_ type: V.Type, in view: UIView) -> V? {
        if let match = view as? V { return match }
        for child in view.subviews {
            if let match = firstSubview(type, in: child) { return match }
        }
        return nil
    }

    func withWindow(_ body: (UIWindow) async throws -> Void) async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousKeyWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        defer {
            window.isHidden = true
            window.rootViewController = nil
            window.windowScene = nil
            previousKeyWindow?.makeKey()
        }
        try await body(window)
    }
}
