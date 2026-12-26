import Foundation
import SQLite3

// This is the desktop app's live index. It is independent of the recent-chat limit.
// Failure to read it must never look like a successful empty list.
enum LiveTurns {
  static func ids(
    since: Date, database: URL = LocalStore.home.appendingPathComponent("sqlite/codex.db")
  ) -> Set<String>? {
    var db: OpaquePointer?
    var stmt: OpaquePointer?
    defer {
      sqlite3_finalize(stmt)
      sqlite3_close(db)
    }
    guard
      sqlite3_open_v2(database.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        == SQLITE_OK
    else { return nil }
    sqlite3_busy_timeout(db, 150)
    let sql = """
      SELECT thread_id, dense_rank() OVER (ORDER BY profile, account_id, user_id, launch_id)
      FROM active_chat_turns WHERE observed_at_ms >= ?
      """
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
    sqlite3_bind_int64(stmt, 1, Int64(since.timeIntervalSince1970 * 1000))
    var ids = Set<String>()
    while true {
      let step = sqlite3_step(stmt)
      if step == SQLITE_DONE { return ids }
      guard step == SQLITE_ROW, sqlite3_column_int(stmt, 1) == 1 else { return nil }
      if let raw = sqlite3_column_text(stmt, 0) {
        let id = String(cString: raw)
        if UUID(uuidString: id) != nil { ids.insert(id) }
      }
    }
  }
}

struct RunningEntry: Identifiable, Equatable {
  let chat: Chat
  let waiting: Bool
  let turn: String
  var id: String { chat.id }
}

struct RecentRemoval {
  let token = UUID()
  let chatID: String
  let title: String
  let position: Int
  let focus: Focus
}

extension Model {
  var availableRuns: [RunningEntry] {
    runs.filter { !pinned.contains($0.id) && ignoredRuns[$0.id] == nil }
  }
  func updateRuns(_ values: [RunningEntry]?) {
    guard let values else {
      if runsReady { runsReady = false }
      return
    }
    let live = Dictionary(uniqueKeysWithValues: values.map { ($0.id, $0.turn) })
    let kept = ignoredRuns.filter { id, old in
      guard let new = live[id] else { return false }
      return new.isEmpty || old.isEmpty || old == new
    }
    if kept != ignoredRuns { ignoredRuns = kept }
    if runs != values { runs = values }
    if !runsReady { runsReady = true }
  }
  func reviewable(_ snapshot: [RunningEntry]) -> Set<String> {
    guard runsReady else { return [] }
    let available = availableRuns
    return Set(
      snapshot.filter { old in
        available.contains { live in
          live.id == old.id && (old.turn.isEmpty || old.turn == live.turn)
        }
      }.map(\.id))
  }
  func addReviewed(_ snapshot: [RunningEntry], selection: Set<String>) {
    guard runsReady else { return }
    let remaining = reviewable(snapshot)
    var seen = Set(pinned)
    let ids = snapshot.map(\.id).filter {
      selection.contains($0) && remaining.contains($0) && seen.insert($0).inserted
    }
    guard !ids.isEmpty else { return }
    set(pinned + ids)
  }
  func removeChat(_ id: String) {
    guard let position = pinned.firstIndex(of: id) else { return }
    noteHover(id, false)
    let step = RecentRemoval(
      chatID: id, title: chat(id)?.title ?? "会话", position: position, focus: focus)
    removals.append(step)
    set(pinned.filter { $0 != id })
    DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
      self?.removals.removeAll { $0.token == step.token }
    }
  }
  func undoRemove() {
    guard let step = removals.popLast(), !pinned.contains(step.chatID) else { return }
    let id = step.chatID
    var ids = pinned
    ids.insert(id, at: min(step.position, ids.count))
    var restored = focus
    if step.focus.bookmarks?.contains(id) == true { restored.mark(id) }
    if step.focus.resume == id && restored.resume == nil { restored.resume = id }
    if step.focus.route.filter({ $0 != id }) == restored.route { restored.route = step.focus.route }
    if let i = step.focus.ids.firstIndex(of: id), !restored.ids.contains(id) {
      restored.ids.insert(id, at: min(i, restored.ids.count))
    }
    if step.focus.manual.contains(id) { restored.manual.insert(id) }
    if step.focus.unread.contains(id) { restored.unread.insert(id) }
    restored.stamps[id] = step.focus.stamps[id]
    focus = restored
    set(ids)
  }
}

func checkLiveTurns(in dir: String) throws {
  let url = URL(fileURLWithPath: dir).appendingPathComponent(UUID().uuidString + ".sqlite")
  var db: OpaquePointer?
  precondition(sqlite3_open(url.path, &db) == SQLITE_OK)
  defer {
    sqlite3_close(db)
    try? FileManager.default.removeItem(at: url)
  }
  func sql(_ text: String) { precondition(sqlite3_exec(db, text, nil, nil, nil) == SQLITE_OK) }
  let start = Date(timeIntervalSince1970: 1)
  precondition(LiveTurns.ids(since: start, database: url) == nil)
  sql(
    "CREATE TABLE active_chat_turns(profile,account_id,user_id,launch_id,thread_id,observed_at_ms)")
  let rows = ["地图切片", "离线同步", "搜索快捷键", "封面插画", "提醒适配"].enumerated().map { i, name in
    RunningEntry(
      chat: Chat(id: UUID().uuidString, title: name, project: "测试项目", updated: Date(), path: ""),
      waiting: i == 3, turn: "first")
  }
  for entry in rows { sql("INSERT INTO active_chat_turns VALUES(1,1,1,1,'\(entry.id)',2000)") }
  sql("INSERT INTO active_chat_turns VALUES(1,1,1,0,'\(UUID().uuidString)',500)")
  sql("INSERT INTO active_chat_turns VALUES(1,1,1,1,'\(rows[0].id)',2000)")
  precondition(LiveTurns.ids(since: start, database: url) == Set(rows.map(\.id)))
  sql("INSERT INTO active_chat_turns VALUES(1,1,2,1,'\(UUID().uuidString)',2000)")
  precondition(LiveTurns.ids(since: start, database: url) == nil)
  let domain = "local.focus.review." + UUID().uuidString
  let m = Model()
  m.preferences = UserDefaults(suiteName: domain)!
  defer { m.preferences.removePersistentDomain(forName: domain) }
  m.busy = true  // never launch real refreshes in this fixture
  m.chats = rows.map(\.chat)
  let keys = rows.map(\.id)
  let first = Array(keys.prefix(3))
  m.pinned = first
  m.updateRuns(rows)
  let offered = m.availableRuns
  precondition(offered.map(\.id) == Array(keys.suffix(2)) && m.pinned == first)
  m.updateRuns(nil)
  m.addReviewed(offered, selection: Set(keys))
  precondition(m.pinned == first)
  m.updateRuns(rows)
  m.addReviewed(offered, selection: [keys[4]])
  precondition(m.pinned == first + [keys[4]])
  m.updateRuns(Array(rows.prefix(3)))
  m.addReviewed(offered, selection: Set(keys))
  precondition(m.pinned == first + [keys[4]])
  m.updateRuns(rows)
  m.addReviewed(offered, selection: Set(keys))
  precondition(m.pinned == first + [keys[4], keys[3]] && m.availableRuns.isEmpty)
  let ordered = m.pinned
  m.focus.mark(keys[1])
  m.focus.remind(keys[1])
  m.focus.visit(keys[1])
  m.focus.arrive(keys[3], interrupting: true)
  m.removeChat(keys[1])
  m.removeChat(keys[2])
  precondition(m.availableRuns.isEmpty && m.pinned.count == 3)
  m.undoRemove()
  m.undoRemove()
  precondition(
    m.pinned == ordered && m.focus.resume == keys[1] && m.focus.manual.contains(keys[1])
      && m.focus.bookmarks?.contains(keys[1]) == true)
  m.removeChat(keys[2])
  m.updateRuns(rows)
  precondition(m.availableRuns.isEmpty)
  var changed = rows
  changed[2] = RunningEntry(chat: rows[2].chat, waiting: false, turn: "second")
  m.updateRuns(changed)
  precondition(m.availableRuns.map(\.id) == [keys[2]] && m.reviewable(rows).isEmpty)
  print("OK 5 running, 3 pinned, review 2, selection, ended turns, undo, next turn and isolation")
}
