import Foundation
import SwiftUI

// Read only the two published defaults values. The optional CLI fallback is separate.
struct Quota: Equatable {
  struct Metric: Decodable, Equatable {
    let kind: String
    let remainingFraction: Double?
    let remainingValue: Double?
    let resetAtUTC: Date?
    let lastUpdatedAtUTC: Date?
  }
  struct Snapshot: Decodable, Equatable {
    let provider: String
    let fetchState: String
    let fetchedAtUTC: Date?
    let metrics: [Metric]
  }
  struct Settings: Decodable {
    let hiddenPanelProviders: [String]?
    let refreshIntervalMinutes: Int?
  }
  static let baseline = 62_500.0
  static let domain = "com.wojciechmaj.ai-usage"
  var snapshots: [Snapshot] = []
  var viaCLI = false
  var hidden = Set<String>()
  var lifetime: TimeInterval = 180
  static func load() -> Self {
    func value(_ key: String) -> Data? {
      CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? Data
    }
    return decode(value("providerSnapshots"), value("displayPreferences"))
  }
  static func decode(_ data: Data?, _ prefs: Data?) -> Self {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let settings = prefs.flatMap { try? decoder.decode(Settings.self, from: $0) }
    let items = data.flatMap { try? decoder.decode([Snapshot].self, from: $0) } ?? []
    return Self(
      snapshots: items.filter { ["codex", "antigravity"].contains($0.provider) },
      hidden: Set(settings?.hiddenPanelProviders ?? []),
      lifetime: max(180, Double(settings?.refreshIntervalMinutes ?? 1) * 120 + 30))
  }
  enum Kind: String, CaseIterable {
    case credits = "codexCredits"
    case week = "codexWeekly"
    case short = "geminiFiveHour"
    case long = "geminiWeekly"
    var host: String { self == .credits || self == .week ? "codex" : "antigravity" }
  }
  func snapshot(_ host: String) -> Snapshot? { snapshots.first { $0.provider == host } }
  func metric(_ k: Kind) -> Metric? { snapshot(k.host)?.metrics.first { $0.kind == k.rawValue } }
  func valid(_ k: Kind, _ now: Date) -> Bool {
    guard !hidden.contains(k.host), let s = snapshot(k.host), s.fetchState == "ok",
      let m = metric(k), let t = m.lastUpdatedAtUTC ?? s.fetchedAtUTC,
      (-60...lifetime).contains(now.timeIntervalSince(t))
    else { return false }
    return m.resetAtUTC.map { $0 > now } ?? true
  }
  func percent(_ k: Kind, _ now: Date) -> String {
    guard valid(k, now), let m = metric(k) else { return "—" }
    if k == .credits, let value = m.remainingValue {
      return String(format: "%.2f%%", max(0, value) * 100 / Self.baseline)
    }
    guard let fraction = m.remainingFraction, (0...1).contains(fraction) else { return "—" }
    return "\(Int((fraction*100).rounded()))%"
  }
}

extension Quota {
  var hosts: [String] {
    ["codex", "antigravity"].filter { !hidden.contains($0) && snapshot($0) != nil }
  }
  func title(_ host: String) -> String { host == "codex" ? "Codex" : "Gemini" }
  func updated(_ host: String, _ now: Date) -> String {
    guard let s = snapshot(host), let t = s.fetchedAtUTC else { return "暂无数据" }
    let clock = t.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    if s.fetchState != "ok" || now.timeIntervalSince(t) > lifetime {
      return "待更新 · "
        + t.formatted(
          .dateTime.month(.twoDigits).day(.twoDigits).hour(.twoDigits(amPM: .omitted)).minute(
            .twoDigits
          ).locale(Locale(identifier: "zh_CN")))
    }
    return clock + " 更新"
  }
  func reset(_ k: Kind, _ now: Date) -> String {
    guard valid(k, now), let date = metric(k)?.resetAtUTC else { return "待更新" }
    let minutes = Int(ceil(date.timeIntervalSince(now) / 60))
    let time = date.formatted(
      .dateTime.month(.twoDigits).day(.twoDigits).hour(.twoDigits(amPM: .omitted)).minute(
        .twoDigits
      ).locale(Locale(identifier: "zh_CN")))
    let left =
      minutes >= 1440 ? "\(minutes/1440)天\(minutes%1440/60)时" : "\(minutes/60)时\(minutes%60)分"
    return left + "后 · " + time
  }
}

struct QuotaFooter: View {
  @ObservedObject var m: Model
  var q: Quota { m.quota }
  func pair(_ label: String, _ k: Quota.Kind, _ now: Date) -> some View {
    HStack(spacing: 4) {
      Text(label).foregroundStyle(.secondary)
      Text(q.percent(k, now)).fontWeight(.medium)
    }.lineLimit(1).minimumScaleFactor(0.85)
  }
  func line(_ label: String, _ text: String) -> some View {
    HStack(spacing: 4) {
      Text(label).foregroundStyle(.secondary)
      Spacer(minLength: 2)
      Text(text)
    }
    .lineLimit(1).minimumScaleFactor(0.85).frame(height: 18)
  }
  @ViewBuilder func details(_ host: String, _ now: Date) -> some View {
    if host == "codex" {
      if q.valid(.credits, now), let balance = q.metric(.credits)?.remainingValue {
        line(
          "点数余额",
          balance.formatted(.number.precision(.fractionLength(0...2))) + " / "
            + Quota.baseline.formatted(.number.precision(.fractionLength(0))))
      } else {
        line("点数余额", "待更新")
      }
      line("周重置", q.reset(.week, now))
    } else {
      line("5 小时重置", q.reset(.short, now))
      line("周重置", q.reset(.long, now))
    }
    line(host == "antigravity" && q.viaCLI ? "agy CLI" : "AI Usage", q.updated(host, now))
  }
  var body: some View {
    TimelineView(.periodic(from: .now, by: 10)) { tick in
      Button {
        m.quotaOpen.toggle()
        m.onSize()
      } label: {
        VStack(spacing: 0) {
          Divider().padding(.bottom, 5)
          ForEach(q.hosts, id: \.self) { host in
            let codex = host == "codex"
            HStack(spacing: 0) {
              Text(q.title(host)).fontWeight(.medium).frame(width: 54, alignment: .leading)
              pair(codex ? "点数" : "5 小时", codex ? .credits : .short, tick.date)
                .frame(width: 94, alignment: .leading)
              pair("周剩余", codex ? .week : .long, tick.date)
              Spacer(minLength: 1)
              if host == q.hosts.first {
                Image(systemName: m.quotaOpen ? "chevron.up" : "chevron.down")
                  .font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
              }
            }.frame(height: 21)
            if m.quotaOpen {
              details(host, tick.date).font(.system(size: 11)).padding(.horizontal, 1)
            }
          }
        }.font(.system(size: 11.5)).monospacedDigit().padding(.horizontal, 17)
          .padding(.bottom, 9).frame(maxWidth: .infinity).contentShape(Rectangle())
      }.buttonStyle(.plain).help("AI Usage · 剩余额度，点击查看点数余额、重置时间及更新时间")
    }.frame(height: m.quotaHeight)
  }
}

func checkQuota(_ live: Quota) {
  let now = Date()
  let m = Quota.Metric(
    kind: "codexCredits", remainingFraction: nil, remainingValue: 31250, resetAtUTC: nil,
    lastUpdatedAtUTC: now)
  let w = Quota.Metric(
    kind: "codexWeekly", remainingFraction: 0.694, remainingValue: nil,
    resetAtUTC: now.addingTimeInterval(50), lastUpdatedAtUTC: now)
  var q = Quota(snapshots: [
    .init(provider: "codex", fetchState: "ok", fetchedAtUTC: now, metrics: [m, w])
  ])
  precondition(q.percent(.credits, now) == "50.00%" && q.percent(.week, now) == "69%")
  precondition(q.percent(.week, now.addingTimeInterval(51)) == "—")
  precondition(q.percent(.credits, now.addingTimeInterval(181)) == "—")
  q.hidden = ["codex"]
  precondition(q.percent(.credits, now) == "—" && q.hosts.isEmpty)
  precondition(Quota.decode(Data(), nil).percent(.long, now) == "—" && Quota().hosts.isEmpty)
  print(
    "OK usage, reset, timeout, hidden, missing. Sample:",
    Quota.Kind.allCases.map { live.percent($0, now) })
}
