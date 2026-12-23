import Foundation

// Optional adapter for versions of AI Usage that do not publish Gemini metrics.
enum GeminiFallback {
  static let key = "enableGeminiCLI"
  static func parse(_ data: Data, now: Date) -> Quota.Snapshot? {
    struct Report: Decodable { let response: String }
    guard let report = try? JSONDecoder().decode(Report.self, from: data) else { return nil }
    let windows = ["Five Hour Limit Remaining": Quota.Kind.short, "Weekly Limit Remaining": .long]
    var metrics: [Quota.Metric] = []
    let iso = ISO8601DateFormatter()
    for line in report.response.split(whereSeparator: \.isNewline) {
      let columns = line.split(separator: "\t", omittingEmptySubsequences: false)
      guard columns.count >= 3, columns[0] == "Gemini Models",
        let window = windows[String(columns[1])],
        columns[2].last == "%", let value = Double(columns[2].dropLast()), (0...100).contains(value)
      else { continue }
      let date = columns.count > 3 ? iso.date(from: String(columns[3])) : nil
      metrics.append(
        .init(
          kind: window.rawValue, remainingFraction: value / 100, remainingValue: nil,
          resetAtUTC: date.flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil },
          lastUpdatedAtUTC: now))
    }
    guard !metrics.isEmpty else { return nil }
    return .init(provider: "antigravity", fetchState: "ok", fetchedAtUTC: now, metrics: metrics)
  }
  static func fetch() -> Quota.Snapshot? {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let options = [
      home.appendingPathComponent(".local/bin/agy").path, "/opt/homebrew/bin/agy",
      "/usr/local/bin/agy",
    ]
    guard let path = options.first(where: FileManager.default.isExecutableFile(atPath:)) else {
      return nil
    }
    let cli = Process()
    cli.executableURL = URL(fileURLWithPath: path)
    cli.arguments = ["usage", "--json"]
    cli.currentDirectoryURL = FileManager.default.temporaryDirectory
    cli.standardInput = FileHandle.nullDevice
    cli.standardError = FileHandle.nullDevice
    let output = Pipe()
    cli.standardOutput = output
    do { try cli.run() } catch { return nil }
    DispatchQueue.global().asyncAfter(deadline: .now() + 20) {
      if cli.isRunning { cli.terminate() }
    }
    let bytes = output.fileHandleForReading.readDataToEndOfFile()
    cli.waitUntilExit()
    return cli.terminationStatus == 0 ? parse(bytes, now: Date()) : nil
  }
}
extension Model {
  func includeGemini(_ value: inout Quota) {
    guard preferences.bool(forKey: GeminiFallback.key), !value.hidden.contains("antigravity"),
      value.snapshot("antigravity") == nil
    else { return }
    if let cached = geminiCache {
      value.snapshots.append(cached)
      value.viaCLI = true
    }
    guard !fetchingGemini, Date() >= nextGemini else { return }
    fetchingGemini = true
    nextGemini = Date().addingTimeInterval(60)
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let fresh = GeminiFallback.fetch()
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.fetchingGemini = false
        guard self.preferences.bool(forKey: GeminiFallback.key) else { return }
        self.geminiCache =
          fresh
          ?? .init(provider: "antigravity", fetchState: "failed", fetchedAtUTC: nil, metrics: [])
        self.updateQuota()
      }
    }
  }
}
