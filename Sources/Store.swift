import Foundation
import SQLite3

struct Chat: Identifiable, Equatable {
  let id: String
  let title: String
  let project: String
  let updated: Date
  let path: String
  var link: URL? {
    guard UUID(uuidString: id) != nil else { return nil }
    return URL(string: "codex://threads/" + id)
  }
  var age: String {
    let seconds = max(0, Int(-updated.timeIntervalSinceNow))
    if seconds < 60 { return "刚刚" }
    if seconds < 3600 { return "\(seconds / 60) 分钟前" }
    if seconds < 86400 { return "\(seconds / 3600) 小时前" }
    return "\(seconds / 86400) 天前"
  }
}
enum Activity: String {
  case working = "进行中"
  case finished = "已完成"
  case stopped = "已停止"
  case idle = "最近更新"
  case unavailable = "不可用"
}
struct LocalError: LocalizedError {
  var errorDescription: String? { detail }
  let detail: String
  init(_ detail: String) { self.detail = detail }
}
struct LocalStore {
  static let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
  static func read(
    limit: Int, selected: [String], database: URL = home.appendingPathComponent("state_5.sqlite")
  ) throws -> [Chat] {
    var db: OpaquePointer?
    defer { if let db { sqlite3_close(db) } }
    guard
      sqlite3_open_v2(
        database.path, &db,
        SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK
    else { throw ReadFailure.classify(db) }
    sqlite3_busy_timeout(db, 500)
    let keep = selected.filter { UUID(uuidString: $0) != nil }
    let slots = keep.map { _ in "?" }.joined(separator: ",")
    let extra = keep.isEmpty ? "" : " UNION ALL SELECT * FROM visible WHERE id IN (" + slots + ")"
    let sql = """
      WITH visible AS (
      SELECT t.id, coalesce(nullif(trim(t.name),''),substr(t.title,1,72),''), coalesce(p.name,t.cwd,''), t.updated_at, t.rollout_path,coalesce(t.updated_at_ms,t.updated_at*1000) AS stamp
      FROM threads t LEFT JOIN projects p ON p.id=t.project_id
      WHERE t.archived=0 AND t.source IN ('vscode','cli','appServer','desktop') AND t.attached_thread_parent_id IS NULL
      )
      SELECT * FROM (SELECT * FROM visible ORDER BY stamp DESC LIMIT ?) \(extra) ORDER BY stamp DESC
      """
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
      throw ReadFailure.classify(db)
    }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int(stmt, 1, Int32(limit))
    for (idx, id) in keep.enumerated() {
      sqlite3_bind_text(
        stmt, Int32(idx + 2), id, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }
    func field(_ i: Int32) -> String {
      sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
    }
    var chats: [Chat] = []
    var seen = Set<String>()
    while true {
      let step = sqlite3_step(stmt)
      if step == SQLITE_DONE { break }
      guard step == SQLITE_ROW else { throw ReadFailure.classify(db) }
      let id = field(0)
      guard UUID(uuidString: id) != nil, seen.insert(id).inserted else { continue }
      let name = field(1).split(whereSeparator: { $0.isNewline }).joined(separator: " ")
      let dir = (field(2) as NSString).lastPathComponent
      let label = Int(dir) != nil || dir == "new-chat" ? "独立会话" : dir
      chats.append(
        Chat(
          id: id, title: name.isEmpty ? "未命名对话 · " + id.suffix(5) : String(name.prefix(120)),
          project: label,
          updated: Date(timeIntervalSince1970: Double(sqlite3_column_int64(stmt, 3))),
          path: field(4)))
    }
    return chats
  }
}
// Scan the last few MiB once. Later passes consume only appended complete records.
final class LogWatcher {
  struct Cursor {
    var position: UInt64 = 0
    var inode: UInt64 = 0
    var last: Activity = .idle
    var skipPartial = false
    var time: Double = 0
    var finishedAt = ""
    var turn = ""
    var questions = Questions()
  }
  var cache: [String: Cursor] = [:]
  func status(_ chat: Chat) -> Activity {
    let path = chat.path
    guard path.hasPrefix(LocalStore.home.path + "/sessions/"),
      let attrs = try? FileManager.default.attributesOfItem(atPath: path),
      let size = (attrs[.size] as? NSNumber)?.uint64Value,
      let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value
    else { return .idle }
    var c = cache[chat.id] ?? Cursor()
    let stamp = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
    if c.inode == inode && c.position == size && c.time == stamp { return c.last }
    if c.inode != inode || size < c.position || (size == c.position && c.time != stamp) {
      c = Cursor(inode: inode)
    }
    let bound: UInt64 = 4 * 1024 * 1024
    if size - c.position > bound {
      c.position = size - bound
      c.skipPartial = true
      c.last = .idle
    }
    guard let handle = FileHandle(forReadingAtPath: path) else { return .idle }
    defer { try? handle.close() }
    do {
      try handle.seek(toOffset: c.position)
      guard let data = try handle.read(upToCount: Int(size - c.position)) else { return c.last }
      guard let end = data.lastIndex(of: 10) else { return c.last }
      let span = data[...end]
      var lines = span.split(separator: 10, omittingEmptySubsequences: false)
      if c.skipPartial && !lines.isEmpty {
        lines.removeFirst()
        c.skipPartial = false
      }
      c.questions.ingest(lines)
      if let next = Self.event(lines) {
        c.last = next.0
        c.finishedAt = next.1
        if next.0 == .working { c.turn = next.2 }
      }
      c.position += UInt64(span.count)
      c.time = stamp
      cache[chat.id] = c
      return c.last
    } catch { return .idle }
  }
  static func latest(_ lines: [Data]) -> Activity? { event(lines)?.0 }
  static func event(_ lines: [Data]) -> (Activity, String, String)? {
    for line in lines.reversed() {
      guard line.prefix(240).range(of: Data("\"event_msg\"".utf8)) != nil,
        let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
        obj["type"] as? String == "event_msg",
        let body = obj["payload"] as? [String: Any], let type = body["type"] as? String
      else { continue }
      switch type {
      case "task_started":
        return (.working, "", body["turn_id"] as? String ?? obj["timestamp"] as? String ?? "")
      case "task_complete": return (.finished, obj["timestamp"] as? String ?? "", "")
      case "turn_aborted", "turn_failed": return (.stopped, "", "")
      default: continue
      }
    }
    return nil
  }
}

extension LocalStore {
  // Optional signal. Never merge identities or write to Codex.
  static func unread() -> Set<String>? {
    var db: OpaquePointer?
    var stmt: OpaquePointer?
    defer {
      sqlite3_finalize(stmt)
      sqlite3_close(db)
    }
    guard
      sqlite3_open_v2(
        home.appendingPathComponent(".codex-global-state.sqlite").path, &db, SQLITE_OPEN_READONLY,
        nil) == SQLITE_OK,
      sqlite3_prepare_v2(
        db,
        "SELECT value FROM settings WHERE scope='global' AND key='electron-thread-read-state-v1'",
        -1, &stmt, nil) == SQLITE_OK,
      sqlite3_step(stmt) == SQLITE_ROW, let value = sqlite3_column_text(stmt, 0),
      let dict = try? JSONSerialization.jsonObject(with: Data(String(cString: value).utf8))
        as? [String: Any],
      dict["version"] as? Int == 1,
      let identities = dict["unreadByIdentity"] as? [String: [String: [String]]],
      identities.count == 1, let hosts = identities.values.first
    else { return nil }
    let local = hosts.filter { $0.key.hasPrefix("local:") }
    guard local.count == 1, let ids = local.values.first else { return nil }
    return Set(ids)
  }
}
