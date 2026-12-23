import Foundation

struct Focus: Equatable, Codable {
  var route: [String] = []
  var current: String? { route.last }
  var back: String? { route.count == 2 ? route.first : nil }
  var ids: [String] = []
  var stamps: [String: String] = [:]
  var unread = Set<String>()
  var manual = Set<String>()
  var next: String? { ids.first { $0 != current } }
  mutating func trim(_ selected: [String]) {
    route.removeAll { !selected.contains($0) }
    ids.removeAll { !selected.contains($0) }
    manual.formIntersection(selected)
    unread.formIntersection(selected)
    stamps = stamps.filter { selected.contains($0.key) }
  }
  mutating func visit(_ id: String) {
    route.removeAll { $0 == id }
    route.append(id)
    route = Array(route.suffix(2))
  }
  mutating func seen(_ id: String) {
    ids.removeAll { $0 == id }
    manual.remove(id)
  }
  mutating func remind(_ id: String) {
    seen(id)
    ids.append(id)
    manual.insert(id)
  }
  mutating func sync(
    _ selected: [String], _ flags: [String: Activity], _ dates: [String: String],
    _ native: Set<String>?
  ) {
    trim(selected)
    var incoming = [String]()
    for id in selected {
      guard flags[id] == .finished, let date = dates[id], !date.isEmpty else {
        seen(id)
        if flags[id] == .working { stamps[id] = "" }
        continue
      }
      let fresh = stamps[id] != date
      let wasTracked = stamps[id] != nil
      if fresh {
        seen(id)
        stamps[id] = date
        if wasTracked || native?.contains(id) == true { incoming.append(id) }
      } else if !manual.contains(id), unread.contains(id), native?.contains(id) == false {
        seen(id)
      }
    }
    if let native { unread = native.intersection(selected) }
    ids.append(contentsOf: incoming.sorted { dates[$0]! < dates[$1]! })
  }
}
func checkFocus() {
  var f = Focus()
  let ids = ["a", "b", "c", "d"]
  let flags: [String: Activity] = ["a": .finished, "b": .finished, "c": .finished, "d": .working]
  let dates = ["a": "2", "b": "2", "c": "1"]
  f.sync(ids, flags, dates, Set(ids + ["other"]))
  precondition(f.ids == ["c", "a", "b"])
  f.visit("c")
  precondition(f.next == "a")
  f.visit("a")
  f.visit(f.back!)
  precondition(f.current == "c" && f.back == "a")
  f.seen("c")
  f.remind("a")
  precondition(f.next == "b")
  f.sync(ids, flags, dates, [])
  precondition(f.ids == ["a"])
  f.sync(ids, ["a": .working], [:], nil)
  precondition(f.next == nil)
  f.sync(ids, flags, ["a": "3", "b": "2", "c": "1"], nil)
  precondition(f.ids == ["a"])
  f.trim(["b"])
  precondition(f.ids.isEmpty && f.back == nil && f.current == nil)
  print("OK focus routing, queue, unread, restart, exclusions")
}
