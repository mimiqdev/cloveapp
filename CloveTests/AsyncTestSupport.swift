import Testing

/// Suspends between probes while I/O and model updates finish.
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
