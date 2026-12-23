import Foundation

// Keep call IDs and outstanding indexes in memory. Never save prompts or replies.
struct Questions {
  var calls: [String: Set<Int>] = [:]
  var pending: Bool { !calls.isEmpty }
  mutating func ingest(_ lines: [Data]) {
    for line in lines {
      let prefix = line.prefix(360)
      guard
        prefix.range(of: Data("\"event_msg\"".utf8)) != nil
          || (pending && prefix.range(of: Data("\"role\":\"user\"".utf8)) != nil)
      else { continue }
      guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
        let p = obj["payload"] as? [String: Any], let type = p["type"] as? String
      else { continue }
      switch type {
      case "task_started", "turn_aborted", "turn_failed": calls.removeAll()
      case "item_completed":
        guard let item = p["item"] as? [String: Any], item["type"] as? String == "AgentMessage",
          let id = item["id"] as? String, let qs = item["questions"] as? [Any], !qs.isEmpty
        else { continue }
        calls[id] = Set(qs.indices)
      case "message":
        guard p["role"] as? String == "user", let content = p["content"] as? [[String: Any]] else {
          continue
        }
        for part in content {
          let start = "<send_user_message_question_reply>"
          let end = "</send_user_message_question_reply>"
          guard
            let text = (part["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
            text.hasPrefix(start), text.hasSuffix(end),
            let answers = try? JSONSerialization.jsonObject(
              with: Data(text.dropFirst(start.count).dropLast(end.count).utf8)) as? [[String: Any]]
          else { continue }
          for answer in answers {
            guard let key = answer["questionItemId"] as? String,
              let tuple = try? JSONSerialization.jsonObject(with: Data(key.utf8)) as? [Any],
              tuple.count == 3,
              let id = tuple[1] as? String, let index = tuple[2] as? Int
            else { continue }
            calls[id]?.remove(index)
            if calls[id]?.isEmpty == true { calls.removeValue(forKey: id) }
          }
        }
      default: break
      }
    }
  }
}

func checkQuestions() throws {
  var q = Questions()
  func event(_ p: [String: Any], _ kind: String = "event_msg") throws -> Data {
    try JSONSerialization.data(withJSONObject: ["type": kind, "payload": p])
  }
  func reply(_ i: Int) throws -> Data {
    let json = try JSONSerialization.data(withJSONObject: [
      ["questionItemId": "[\"request_user_input_async\",\"test\",\(i)]"]
    ])
    let text =
      "<send_user_message_question_reply>" + String(decoding: json, as: UTF8.self)
      + "</send_user_message_question_reply>"
    return try event(
      ["type": "message", "role": "user", "content": [["text": text]]], "response_item")
  }
  let ask = try event([
    "type": "item_completed",
    "item": ["type": "AgentMessage", "id": "test", "questions": [["title": "A"], ["title": "B"]]],
  ])
  q.ingest([ask])
  precondition(q.pending)
  q.ingest([try reply(0)])
  precondition(q.pending)
  q.ingest([try reply(1)])
  precondition(!q.pending)
  q.ingest([ask, try event(["type": "turn_aborted"])])
  precondition(!q.pending)
  print("OK questions, partial replies, cancellation")
}
