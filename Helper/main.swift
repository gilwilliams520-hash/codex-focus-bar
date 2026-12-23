import Foundation

guard CommandLine.arguments.count == 2, let action = CommandLine.arguments.last,
  ["toggle-previous", "next-completed", "status"].contains(action)
else { exit(64) }
guard
  let port = CFMessagePortCreateRemote(
    nil, "io.github.gilwilliams520-hash.codex-focus-bar.control" as CFString)
else { exit(69) }
var reply: Unmanaged<CFData>?
let result = CFMessagePortSendRequest(
  port, 0, Data(action.utf8) as CFData, 1, 2, CFRunLoopMode.defaultMode.rawValue, &reply)
guard result == 0, let data = reply?.takeRetainedValue() else { exit(75) }
print(String(decoding: data as Data, as: UTF8.self))
