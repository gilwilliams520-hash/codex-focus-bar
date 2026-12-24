import Foundation
import SQLite3

enum ReadFailure: Error, Equatable {
  case missingSchema, unavailable, busy, other

  static func classify(_ db: OpaquePointer?) -> Self {
    guard let db else { return .unavailable }
    switch sqlite3_errcode(db) & 0xff {
    case SQLITE_ERROR:
      let message = String(cString: sqlite3_errmsg(db))
      if message.hasPrefix("no such table:") || message.hasPrefix("no such column:") {
        return .missingSchema
      }
      return .other
    case SQLITE_BUSY, SQLITE_LOCKED: return .busy
    case SQLITE_CANTOPEN, SQLITE_IOERR, SQLITE_READONLY, SQLITE_PERM: return .unavailable
    default: return .other
    }
  }

  var notice: String {
    switch self {
    case .missingSchema: return "Codex 缺少所需表或字段，请检查版本。"
    case .unavailable: return "暂时无法读取 Codex 数据库，正在重试。"
    case .busy: return "Codex 数据库繁忙，正在重试。"
    case .other: return "会话刷新失败，正在重试。"
    }
  }
}

extension Model {
  func recordReadFailure(
    _ failure: ReadFailure, now: TimeInterval = ProcessInfo.processInfo.systemUptime
  ) {
    let start = firstReadFailure ?? now
    firstReadFailure = start
    if now - start >= 60 && error != failure.notice { error = failure.notice }
  }

  func recordReadSuccess() {
    firstReadFailure = nil
    if !error.isEmpty { error = "" }
  }
}

func checkReadRecovery() throws {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: dir) }
  let url = dir.appendingPathComponent("fixture.sqlite")
  func expect(_ expected: ReadFailure) throws {
    do {
      _ = try LocalStore.read(limit: 1, selected: [], database: url)
      preconditionFailure("Expected read failure")
    } catch let failure as ReadFailure { precondition(failure == expected) }
  }
  try expect(.unavailable)
  var db: OpaquePointer?
  precondition(sqlite3_open(url.path, &db) == SQLITE_OK)
  defer { sqlite3_close(db) }
  try expect(.missingSchema)
  func execute(_ sql: String) {
    precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
  }
  execute("CREATE TABLE threads(id TEXT); CREATE TABLE projects(id TEXT, name TEXT)")
  try expect(.missingSchema)
  execute("BEGIN EXCLUSIVE")
  try expect(.busy)
  execute("ROLLBACK")
  execute(
    """
    DROP TABLE threads;
    CREATE TABLE threads(id, name, title, cwd, updated_at, rollout_path, updated_at_ms,
      project_id, archived, source, attached_thread_parent_id);
    INSERT INTO threads VALUES ('00000000-0000-0000-0000-000000000001','Example','','',1,'',1000,NULL,0,'cli',NULL);
    """)
  let m = Model()
  m.chats = try LocalStore.read(limit: 1, selected: [], database: url)
  precondition(m.chats.count == 1)
  let snapshot = m.chats
  m.recordReadFailure(.unavailable, now: 10)
  m.recordReadFailure(.busy, now: 69.99)
  precondition(m.error.isEmpty && m.chats == snapshot)
  m.recordReadFailure(.unavailable, now: 70)
  precondition(m.error == ReadFailure.unavailable.notice && m.chats == snapshot)
  m.recordReadSuccess()
  precondition(m.error.isEmpty && m.firstReadFailure == nil)
  m.recordReadFailure(.missingSchema, now: 90)
  precondition(m.error.isEmpty)
  m.recordReadFailure(.missingSchema, now: 150)
  precondition(m.error == ReadFailure.missingSchema.notice)
  print("OK read-only fixture, busy, missing schema, preserved snapshot, 60s delay, reset")
}
