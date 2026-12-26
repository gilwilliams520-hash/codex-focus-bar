import AppKit
import SwiftUI

final class Model: ObservableObject {
  @Published var lists: [String: [Todo]] = [:]
  @Published var notes: [String: String] = [:]
  var annotate: (String) -> Void = { _ in }
  var noteHover: (String, Bool) -> Void = { _, _ in }
  @Published var chats: [Chat] = []
  @Published var pinned: [String] = []
  @Published var runs: [RunningEntry] = []
  @Published var runsReady = false
  @Published var removals: [RecentRemoval] = []
  var reviewRunning: () -> Void = {}
  var ignoredRuns: [String: String] = [:] {
    didSet { if ignoredRuns != oldValue { preferences.set(ignoredRuns, forKey: "ignoredRuns") } }
  }
  @Published var states: [String: Activity] = [:]
  @Published var lockedLayout: RailLayout?
  @Published var collapsed = false
  var headerHeight: CGFloat {
    switch layout {
    case .full: return 54
    case .compact: return 50
    case .mini: return locked ? 74 : 48
    }
  }
  @Published var quota = Quota()
  @Published var quotaOpen = false
  var quotaHeight: CGFloat {
    quota.hosts.isEmpty ? 0 : 15 + CGFloat(quota.hosts.count) * (quotaOpen ? 75 : 21)
  }
  var fetchingGemini = false
  var nextGemini = Date.distantPast
  var geminiCache: Quota.Snapshot?
  func updateQuota() {
    var latest = Quota.load()
    includeGemini(&latest)
    if latest != quota {
      let changed = quota.hosts != latest.hosts
      quota = latest
      if changed { onSize() }
    }
  }
  var firstReadFailure: TimeInterval?
  @Published var error = ""
  @Published var busy = false
  @Published var limit = 30
  @Published var query = ""
  @Published var draft: [String] = []
  @Published var focus = Focus() {
    didSet {
      if oldValue != focus { preferences.set(try? JSONEncoder().encode(focus), forKey: "focusV2") }
    }
  }
  var previousChat: Chat? { focus.previous.flatMap(chat) }
  var goBack: () -> Void = {}
  @Published var asking: [String] = []
  var unanswered: [String] { asking.filter { pinned.contains($0) } }
  var nextID: String? {
    unanswered.first { $0 != focus.current }
      ?? focus.ids.first { $0 != focus.current && !unanswered.contains($0) }
  }
  var nextChat: Chat? { nextID.flatMap(chat) }
  var count: Int { Set(unanswered + focus.ids).count }
  var autoCheck = ""
  var picker = false
  var onSize: () -> Void = {}
  var choose: () -> Void = {}
  var closePicker: () -> Void = {}
  var jump: (Chat) -> Void = { _ in }
  var hide: () -> Void = {}
  var preferences = UserDefaults.standard
  let queue = DispatchQueue(label: "local.focus.reader", qos: .utility)
  let watcher = LogWatcher()
  var counter = 0
  var pending = false
  func start() {
    restoreLayout()
    ignoredRuns = preferences.dictionary(forKey: "ignoredRuns") as? [String: String] ?? [:]
    readNotes()
    pinned = (preferences.stringArray(forKey: "threads") ?? []).filter {
      UUID(uuidString: $0) != nil
    }
    pinned.forEach(loadList)
    if let data = preferences.data(forKey: "focusV2"),
      var saved = try? JSONDecoder().decode(Focus.self, from: data)
    {
      saved.trim(pinned)
      focus = saved
    }
    refresh()
  }
  func chat(_ id: String) -> Chat? { chats.first { $0.id == id } }
  func refresh(force: Bool = true) {
    if busy {
      pending = pending || force
      return
    }
    counter += 1
    let scheduled = force || counter % 5 == 0 || chats.isEmpty || firstReadFailure != nil
    let old = chats
    let keep = pinned
    let amount = limit
    let launched = NSRunningApplication.runningApplications(
      withBundleIdentifier: "com.openai.codex"
    ).first?.launchDate
    let previousIDs = Set(runs.map(\.id))
    let priorReady = runsReady
    busy = true
    queue.async { [self] in
      do {
        let live = launched.flatMap { LiveTurns.ids(since: $0) }
        let active = live ?? previousIDs
        let reload =
          scheduled || (live != nil && (!priorReady || !active.isSubset(of: Set(old.map(\.id)))))
        let result =
          try reload ? LocalStore.read(limit: amount, selected: Array(active.union(keep))) : old
        var flags: [String: Activity] = [:]
        let tracked = active.union(keep)
        watcher.cache = watcher.cache.filter { tracked.contains($0.key) }
        var entries = [RunningEntry]()
        for c in result where tracked.contains(c.id) {
          let status: Activity = watcher.status(c)
          if active.contains(c.id) {
            let log = watcher.cache[c.id]
            entries.append(
              RunningEntry(chat: c, waiting: log?.questions.pending == true, turn: log?.turn ?? ""))
          }
          if keep.contains(c.id) { flags[c.id] = status }
        }
        let snapshot = live == nil ? nil : entries
        let dates = watcher.cache.mapValues { $0.finishedAt }
        let questions = keep.filter {
          flags[$0] != nil && watcher.cache[$0]?.questions.pending == true
        }
        let native = LocalStore.unread()
        DispatchQueue.main.async { [self] in
          guard pinned == keep else {
            pending = true
            complete()
            return
          }
          updateRuns(snapshot)
          if asking != questions { asking = questions }
          var updated = focus
          updated.sync(keep.filter { flags[$0] != nil }, flags, dates, native)
          if updated != focus { focus = updated }
          if let id = focus.current, focus.ids.contains(id), !focus.manual.contains(id),
            native?.contains(id) == false,
            let stamp = dates[id], autoCheck != id + stamp
          {
            autoCheck = id + stamp
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
              guard let self else { return }
              self.autoCheck = ""
              if self.focus.current == id, self.focus.ids.contains(id),
                !self.focus.manual.contains(id),
                self.focus.stamps[id] == stamp,
                NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.openai.codex",
                LocalStore.unread()?.contains(id) == false
              {
                self.focus.seen(id)
              }
            }
          }
          if result != chats { chats = result }
          if flags != states { states = flags }
          if reload { recordReadSuccess() }
          complete()
        }
      } catch {
        let failure = error as? ReadFailure ?? .other
        DispatchQueue.main.async { [self] in
          self.updateRuns(nil)
          self.recordReadFailure(failure)
          complete()
        }
      }
    }
  }
  func complete() {
    busy = false
    if pending {
      pending = false
      refresh()
    }
  }
  func set(_ ids: [String]) {
    let removed = Set(pinned).subtracting(ids)
    for entry in runs where removed.contains(entry.id) { ignoredRuns[entry.id] = entry.turn }
    for id in ids where ignoredRuns[id] != nil { ignoredRuns[id] = nil }
    removals.removeAll { ids.contains($0.chatID) }
    ids.filter { !pinned.contains($0) }.forEach(loadList)
    focus.trim(ids)
    pinned = ids
    preferences.set(ids, forKey: "threads")
    if !locked { collapsed = false }
    onSize()
    refresh()
  }
  func accept() {
    set(draft)
    closePicker()
  }
  func change(_ id: String, by delta: Int) {
    guard let i = pinned.firstIndex(of: id), pinned.indices.contains(i + delta) else { return }
    var a = pinned
    a.swapAt(i, i + delta)
    set(a)
  }
  func select(_ id: String) {
    if draft.contains(id) { draft.removeAll { $0 == id } } else { draft.append(id) }
  }
  func fold() {
    collapsed.toggle()
    if locked { preferences.set(collapsed, forKey: "lockedFolded") }
    onSize()
  }
}
struct SmallButton: View {
  let icon: String, tip: String, action: () -> Void
  @State var hover = false
  var body: some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 26, height: 26)
        .background(
          hover ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 7)
        ).contentShape(Rectangle())
    }.buttonStyle(.plain).help(tip).onHover { hover = $0 }
  }
}
struct RailGrip: View {
  let mini: Bool
  let fold: () -> Void
  @State private var over = false
  static let height: CGFloat = 18
  var body: some View {
    Capsule()
      .fill(over ? Color(nsColor: .systemBlue) : Color.primary.opacity(0.45))
      .frame(width: mini ? 21 : 42, height: 4)
      .frame(maxWidth: .infinity).frame(height: Self.height)
      .contentShape(Rectangle()).overlay(DragArea(doubleClick: fold))
      .onHover { over = $0 }
      .help("拖动专注栏 · 双击收起或展开列表")
      .accessibilityLabel("拖动专注栏")
  }
}
struct DragArea: NSViewRepresentable {
  var doubleClick: (() -> Void)? = nil
  final class Handle: NSView {
    var doubleClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) {
      if event.clickCount == 2, let doubleClick {
        doubleClick()
        return
      }
      NSCursor.closedHand.push()
      defer { NSCursor.pop() }
      window?.performDrag(with: event)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
  }
  func makeNSView(context: Context) -> NSView { Handle() }
  func updateNSView(_ nsView: NSView, context: Context) {
    (nsView as? Handle)?.doubleClick = doubleClick
  }
}
struct StatusMark: View {
  var running: Bool
  @Environment(\.accessibilityReduceMotion) var reduce
  var body: some View {
    Group {
      if running && !reduce {
        TimelineView(.animation(minimumInterval: 1 / 30)) { tick in
          let t =
            tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
          ZStack {
            Circle().stroke(.blue.opacity(0.22), lineWidth: 2)
            Circle().trim(from: 0, to: 0.68).stroke(
              AngularGradient(colors: [.blue.opacity(0.10), .blue, .blue], center: .center),
              style: StrokeStyle(lineWidth: 2.3, lineCap: .round)
            ).rotationEffect(.degrees(t * 360))
          }.padding(1.5)
        }
      } else {
        Image(systemName: running ? "ellipsis.circle" : "checkmark.circle.fill").font(
          .system(size: 16, weight: .medium)
        ).foregroundStyle(.blue)
      }
    }.frame(width: 18, height: 18).accessibilityLabel(running ? "进行中" : "已完成")
  }
}
struct ConversationMark: View {
  @ObservedObject var m: Model
  let id: String
  let state: Activity
  var body: some View {
    Group {
      if m.asking.contains(id) {
        Image(systemName: "questionmark.circle.fill").font(.system(size: 17)).foregroundStyle(
          Color(nsColor: .systemBlue))
      } else if state == .working {
        StatusMark(running: true)
      } else if m.focus.ids.contains(id) {
        Circle().fill(Color.blue.opacity(m.nextID == id ? 1 : 0.41)).frame(
          width: 10, height: 10)
      } else if state != .finished {
        Image(systemName: state == .stopped ? "stop.circle" : "minus")
          .font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
      } else {
        Color.clear
      }
    }.frame(width: 18, height: 18)
  }
}
struct ChatRow: View {
  @ObservedObject var m: Model
  let id: String
  let index: Int
  @State var over = false
  var rowHelp: String {
    guard !m.hasNote(id) else { return "" }
    let c = m.chat(id)
    return (c?.title ?? id) + "\n" + (c?.project ?? "") + " · 右键可标注、排序或移出"
  }
  var body: some View {
    let c = m.chat(id)
    let state: Activity = c == nil ? .unavailable : (m.states[id] ?? .idle)
    let active = m.focus.current == id
    Button(action: { if let c { m.jump(c) } else { m.choose() } }) {
      HStack(spacing: 11) {
        ConversationMark(m: m, id: id, state: state)
        VStack(alignment: .leading, spacing: 3) {
          Text(c?.title ?? "读取会话…").font(.system(size: 14, weight: active ? .semibold : .medium))
            .lineLimit(1)
          HStack(spacing: 4) {
            if m.remaining(id) > 0 {
              Color.clear.frame(width: m.remaining(id) > 9 ? 27 : 16, height: 14)
            } else if m.hasNote(id) {
              Image(systemName: "note.text").font(.system(size: 11)).accessibilityLabel("有标注")
            }
            if let c {
              if !c.project.isEmpty {
                Text(c.project).lineLimit(1).truncationMode(.tail)
                Text("·")
              }
              TimelineView(.periodic(from: .now, by: 15)) { _ in
                Text(c.age).monospacedDigit().fixedSize()
              }.fixedSize().layoutPriority(1)
            } else {
              Text(state.rawValue)
            }
          }.font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer(minLength: 2)
        if over {
          Color.clear.frame(width: 21, height: 18)
        } else if m.focus.marked(id) {
          HStack(spacing: 3) {
            Image(systemName: "bookmark.fill")
            if !m.asking.contains(id) && m.nextID != id { Text("续看") }
          }.font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(nsColor: .systemBlue))
            .fixedSize()
        }
        if !over && m.asking.contains(id) {
          Text("等你回答").font(.system(size: 11, weight: .semibold)).foregroundStyle(
            Color(nsColor: .systemBlue)
          ).fixedSize()
        } else if !over && m.nextID == id {
          Text("下一条").fixedSize().font(.system(size: 11, weight: .semibold)).foregroundStyle(
            Color(nsColor: .systemBlue))
        } else if !over && active {
          Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
        }
      }.padding(.horizontal, 12).frame(height: 58)
        .background(
          .primary.opacity(active ? 0.15 : (over ? 0.065 : 0)),
          in: RoundedRectangle(cornerRadius: 15)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
      .overlay(alignment: .bottomLeading) {
        if m.remaining(id) > 0 {
          TodoBadge(count: m.remaining(id)) { m.annotate(id) }.padding(.leading, 38).padding(
            .bottom, 9)
        }
      }.overlay(alignment: .trailing) {
        if over { RemoveButton(m: m, id: id) }
      }.onHover {
        over = $0
        m.noteHover(id, $0)
      }
      .onDisappear { m.noteHover(id, false) }
      .help(rowHelp)
      .accessibilityHint(m.notes[id] ?? "右键可添加标注、排序或移出")
      .contextMenu {
        if m.focus.marked(id) {
          Button("取消续看") { m.focus.unmark(id) }
        } else {
          Button("保留为续看") { m.focus.mark(id) }
        }
        Button(m.hasNote(id) ? "编辑标注与待办…" : "添加标注与待办…") { m.annotate(id) }
        Divider()
        if m.focus.ids.contains(id) {
          Button("标为已看") { m.focus.seen(id) }
          if m.focus.ids.count > 1 { Button("稍后再看") { m.focus.remind(id) } }
          Divider()
        } else if state == .finished {
          Button("重新标为待看") { m.focus.remind(id) }
          Divider()
        }
        Button("上移") { m.change(id, by: -1) }.disabled(index == 0)
        Button("下移") { m.change(id, by: 1) }.disabled(index == m.pinned.count - 1)
        Divider()
        Button("从专注栏移出") { m.removeChat(id) }
      }
  }
}
struct BarView: View {
  @ObservedObject var m: Model
  var body: some View {
    if m.layout == .full { FullBar(m: m) } else { SlimBar(m: m) }
  }
}
struct FullBar: View {
  @ObservedObject var m: Model
  var body: some View {
    VStack(spacing: 0) {
      RailGrip(mini: false, fold: m.fold)
      RailTools(m: m)
      if !m.collapsed {
        Divider().padding(.horizontal, 12)
        if m.pinned.isEmpty {
          Button(action: m.choose) {
            VStack(spacing: 9) {
              Image(systemName: "plus.circle").font(.system(size: 21))
              Text("选择想关注的会话").font(.system(size: 13, weight: .medium))
            }.foregroundStyle(Color.blue).frame(maxWidth: .infinity, maxHeight: .infinity)
              .contentShape(Rectangle())
          }.buttonStyle(.plain)
        } else {
          ScrollView {
            VStack(spacing: 0) {
              ForEach(Array(m.pinned.enumerated()), id: \.element) { i, id in
                ChatRow(m: m, id: id, index: i)
              }
            }.padding(.horizontal, 7).padding(.vertical, 5)
          }.scrollIndicators(.never)
        }
        if !m.error.isEmpty {
          Text(m.error).font(.caption).foregroundColor(.orange).lineLimit(1).padding(.bottom, 4)
        }
        ManageRail(m: m)
        if !m.quota.hosts.isEmpty { QuotaFooter(m: m) }
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .foregroundStyle(Color(nsColor: .labelColor), Color(nsColor: .secondaryLabelColor))
      .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
  }
}
struct SelectRow: View {
  @ObservedObject var m: Model
  let chat: Chat
  @State var over = false
  var body: some View {
    let pos = m.draft.firstIndex(of: chat.id)
    Button(action: { m.select(chat.id) }) {
      HStack(spacing: 12) {
        Image(systemName: pos == nil ? "square" : "checkmark.square.fill").font(.system(size: 17))
          .foregroundColor(pos == nil ? .secondary : .blue)
        VStack(alignment: .leading, spacing: 4) {
          Text(chat.title).lineLimit(1).truncationMode(.middle).font(
            .system(size: 14, weight: .medium))
          Text(chat.project + "  ·  " + chat.age).lineLimit(1).font(.system(size: 12))
            .foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        if let pos { Text("第 \(pos+1) 位").foregroundColor(.blue).font(.caption) }
      }.padding(.horizontal, 12).frame(height: 55).background(
        pos != nil ? Color.blue.opacity(0.09) : over ? Color.primary.opacity(0.045) : .clear,
        in: RoundedRectangle(cornerRadius: 9)
      ).contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { over = $0 }.help(chat.title + "\n" + chat.id)
  }
}
struct ChooseView: View {
  @ObservedObject var m: Model
  var filtered: [Chat] {
    let q = m.query.trimmingCharacters(in: .whitespacesAndNewlines)
    return m.chats.filter {
      q.isEmpty || ($0.title + " " + $0.project + " " + $0.id).localizedCaseInsensitiveContains(q)
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 12) {
        Text("选择专注会话").font(.system(size: 21, weight: .semibold))
        Text("按最近更新排列，勾选顺序就是悬浮栏顺序。建议先选 4～5 条。").foregroundStyle(.secondary).font(.system(size: 13))
        HStack(spacing: 8) {
          HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索会话或项目", text: $m.query).textFieldStyle(.plain)
            if !m.query.isEmpty {
              Button(action: { m.query = "" }) { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain)
            }
          }.padding(8).background(
            Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
          Picker("", selection: $m.limit) {
            ForEach([30, 60, 100, 300], id: \.self) { n in Text("最近 \(n) 条").tag(n) }
          }.labelsHidden().frame(width: 116).onChange(of: m.limit) { m.refresh() }
          SmallButton(icon: "arrow.clockwise", tip: "刷新", action: { m.refresh() })
        }
      }.padding(.horizontal, 22).padding(.vertical, 16)
      Divider()
      if !m.error.isEmpty { Text(m.error).foregroundColor(.orange).padding(8) }
      ScrollView {
        LazyVStack(spacing: 2) {
          if filtered.isEmpty {
            Text(m.busy ? "正在读取本机会话…" : "没有匹配的会话").foregroundStyle(.secondary).padding(.top, 50)
          }
          ForEach(filtered) { chat in SelectRow(m: m, chat: chat) }
        }.padding(.horizontal, 12).padding(.vertical, 8)
      }
      Divider()
      HStack {
        Text("已选 \(m.draft.count) 条").foregroundColor(.blue).fontWeight(.medium)
        Spacer()
        Button("取消", action: m.closePicker).keyboardShortcut(.cancelAction)
        Button("完成", action: m.accept).keyboardShortcut(.defaultAction).buttonStyle(
          .borderedProminent
        ).tint(Color.blue)
      }.controlSize(.large).padding(.horizontal, 22).padding(.vertical, 14)
    }.frame(minWidth: 440, minHeight: 350).background(Color(nsColor: .windowBackgroundColor))
  }
}
