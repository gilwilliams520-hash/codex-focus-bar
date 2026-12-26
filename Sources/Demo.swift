import AppKit
import SwiftUI

func render<T: View>(_ view: T, _ size: NSSize, _ path: String) {
  let host = Host(rootView: view)
  host.frame = NSRect(origin: .zero, size: size)
  let win = NSWindow(
    contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
  win.appearance = NSAppearance(named: .darkAqua)
  win.contentView = host
  host.layoutSubtreeIfNeeded()
  let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
  host.cacheDisplay(in: host.bounds, to: rep)
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
func check(_ dir: String) throws {
  try checkReadRecovery()
  checkFocus()
  try checkQuestions()
  try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
  try checkLiveTurns(in: dir)
  renderReviewExample(dir)
  let now = Date()
  let titles = [
    ("搜索页的键盘操作", "松果笔记"), ("修复离线同步冲突", "松果笔记"), ("空状态插画选哪一版", "纸飞机"), ("导出周报为 PDF", "灯塔看板"),
    ("检查深色模式对比度", "纸飞机"),
  ]
  let a = titles.enumerated().map { i, title in
    Chat(
      id: UUID().uuidString, title: title.0, project: title.1,
      updated: now.addingTimeInterval(-Double([12, 55, 180, 420, 960][i])), path: "")
  }
  let suite = "local.codex.focus.testing." + UUID().uuidString
  let prefs = UserDefaults(suiteName: suite)!
  defer { prefs.removePersistentDomain(forName: suite) }
  let m = Model()
  m.preferences = prefs
  m.chats = a
  for c in a.prefix(5) {
    precondition(c.link?.lastPathComponent == c.id)
    m.select(c.id)
  }
  let keys = m.draft
  m.pinned = keys
  m.states = Dictionary(
    uniqueKeysWithValues: zip(keys, [Activity.working, .working, .working, .finished, .finished]))
  func quota(_ kind: Quota.Kind, _ fraction: Double, _ hours: Int) -> Quota.Metric {
    .init(
      kind: kind.rawValue, remainingFraction: fraction,
      remainingValue: kind == .credits ? 45000 : nil,
      resetAtUTC: hours > 0 ? now.addingTimeInterval(Double(hours) * 3600) : nil,
      lastUpdatedAtUTC: now)
  }
  m.quota = Quota(snapshots: [
    .init(
      provider: "codex", fetchState: "ok", fetchedAtUTC: now,
      metrics: [quota(.credits, 0.72, 0), quota(.week, 0.81, 96)]),
    .init(
      provider: "antigravity", fetchState: "ok", fetchedAtUTC: now,
      metrics: [quota(.short, 0.64, 3), quota(.long, 0.93, 120)]),
  ])
  let events = ["task_started", "task_complete", "turn_aborted"]
  for (e, state) in zip(events, [Activity.working, .finished, .stopped]) {
    let json = try JSONSerialization.data(withJSONObject: [
      "type": "event_msg", "payload": ["type": e],
    ])
    precondition(LogWatcher.latest([json]) == state)
  }

  m.focus.visit(keys[1])
  m.focus.visit(keys[0])
  m.focus.remind(keys[3])
  m.focus.mark(keys[4])
  m.asking = [keys[2]]
  precondition(m.nextChat?.id == keys[2])
  m.focus.visit(keys[2])
  precondition(m.nextChat?.id == keys[3])
  m.focus.visit(keys[0])
  precondition(m.nextChat?.id == keys[2])
  let sample = "方向键已经能选中结果。明天从输入法候选框开始测，别让回车误打开笔记。"
  m.saveNote(keys[0], sample)
  m.saveNote(keys[1], "第二条")
  let reread = Model()
  reread.preferences = prefs
  reread.readNotes()
  precondition(reread.notes[keys[0]] == sample && reread.notes[keys[1]] == "第二条")
  reread.saveNote(keys[1], "改过")
  reread.readNotes()
  precondition(reread.notes[keys[1]] == "改过")
  reread.saveNote(keys[1], "  ")
  m.readNotes()
  precondition(m.notes[keys[0]] == sample && m.notes[keys[1]] == nil)
  let tasks = [
    Todo(text: "测试中文输入法回车"), Todo(text: "支持方向键选择结果", done: true), Todo(text: "补一条空结果测试"),
  ]
  m.saveList(keys[0], tasks + [Todo(text: "  ")])
  reread.loadList(keys[0])
  precondition(reread.lists[keys[0]] == tasks && reread.remaining(keys[0]) == 2)
  reread.saveList(keys[0], tasks.map { Todo(text: $0.text, done: true) })
  precondition(reread.remaining(keys[0]) == 0 && reread.hasNote(keys[0]))
  reread.saveList(keys[0], [])
  reread.loadList(keys[0])
  precondition(reread.lists[keys[0]] == nil && reread.notes[keys[0]] == sample)
  m.saveList(keys[2], tasks)
  precondition(m.hasNote(keys[2]) && m.notes[keys[2]] == nil)
  print("OK checklist, persistence, blank filtering, badges, completion, deletion, note isolation")
  m.lists[keys[2]] = nil
  checkQuota(m.quota)
  let output = try JSONSerialization.data(withJSONObject: [
    "response":
      "Gemini Models\tWeekly Limit Remaining\t93%\nGemini Models\tFive Hour Limit Remaining\t64%\nGemini Models\tFive Hour Limit Remaining\t200%"
  ])
  let parsed = GeminiFallback.parse(output, now: now)!
  precondition(parsed.metrics.count == 2 && parsed.metrics.first?.remainingFraction == 0.93)
  precondition(GeminiFallback.parse(Data(), now: now) == nil)
  var original = m.quota
  m.preferences.set(true, forKey: GeminiFallback.key)
  m.includeGemini(&original)
  precondition(original == m.quota && !m.fetchingGemini)
  print("OK virtual Gemini parser and AI Usage priority")
  let extra = [
    ("离线地图切片", "北岸地图", 90), ("日程提醒适配", "风铃日历", 285), ("批量生成缩略图", "山雀相册", 1220),
    ("整理订阅列表", "雨声电台", 1400), ("订单列表分页", "拾光小店", 1520),
    ("生成封面预览", "海盐工作室", 1360), ("同步阅读进度", "一页读书", 1660), ("导入烘焙记录", "咖啡豆档案", 1880),
    ("更新浇水计划", "青苔花园", 2240),
  ]
  for (title, project, seconds) in extra {
    let chat = Chat(
      id: UUID().uuidString, title: title, project: project,
      updated: now.addingTimeInterval(-Double(seconds)), path: "")
    m.chats.append(chat)
    m.states[chat.id] = .working
  }
  m.chats.sort { $0.updated > $1.updated }
  precondition(m.draft == m.pinned && m.pinned.count == 5 && m.chats.count == 14)
  precondition(m.chats.filter { m.pinned.contains($0.id) }.map(\.id) == m.draft)
  m.restoreLayout()
  precondition(!m.locked && m.layout == .full)
  m.toggleLock()
  m.toggleWidth()
  precondition(m.locked && m.layout == .mini && m.barHeight == 283)
  m.updateRuns(
    m.chats.filter { m.states[$0.id] == .working }.map {
      RunningEntry(chat: $0, waiting: m.asking.contains($0.id), turn: "demo")
    })
  precondition(m.availableRuns.count == extra.count)
  for style in [RailLayout.compact, .mini] {
    m.setLayout(style)
    m.toggleWidth()
    precondition(m.locked && m.layout == .full)
    reread.pinned = keys
    reread.restoreLayout()
    precondition(reread.locked && reread.layout == .full)
    reread.toggleWidth()
    precondition(reread.locked && reread.layout == style)
    m.restoreLayout()
    precondition(m.layout == style && m.locked)
    m.fold()
    reread.restoreLayout()
    precondition(reread.collapsed && reread.lockedLayout == style)
    m.fold()
    precondition(!m.collapsed && m.layout == style)
    render(
      BarView(m: m).background(
        Color(red: 0.09, green: 0.14, blue: 0.21), in: RoundedRectangle(cornerRadius: 22)),
      NSSize(width: style.width, height: m.barHeight),
      dir + "/" + style.rawValue + ".png")
  }
  m.toggleWidth()
  m.fold()
  reread.restoreLayout()
  precondition(reread.locked && reread.collapsed && reread.barHeight == 54)
  m.fold()
  precondition(m.locked && !m.collapsed)
  m.toggleLock()
  reread.restoreLayout()
  precondition(!reread.locked && reread.layout == .full && !reread.collapsed)
  m.toggleLock()
  print("OK manual widths, lock, fold, restart and unlock")
  render(Comparison(m: m), NSSize(width: 1180, height: 1540), dir + "/before-after.png")
  render(Showcase(m: m), NSSize(width: 1180, height: 800), dir + "/overview.png")
  render(
    NotesShowcase(title: a[0].title, text: sample, items: tasks), NSSize(width: 900, height: 500),
    dir + "/notes.png")
  var page = CGRect(x: 0, y: 0, width: 900, height: 536)
  guard
    let pdf = CGContext(
      URL(fileURLWithPath: dir + "/Codex-Focus-Bar.pdf") as CFURL, mediaBox: &page, nil)
  else { throw LocalError("无法创建 PDF") }
  for name in ["before-after", "running-preview", "overview", "notes"] {
    let url = URL(fileURLWithPath: dir + "/" + name + ".png")
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(src, 0, nil)
    else { throw LocalError("演示图读取失败") }
    page.size = NSSize(width: CGFloat(image.width) / 2, height: CGFloat(image.height) / 2)
    pdf.beginPage(mediaBox: &page)
    pdf.draw(image, in: page)
    pdf.endPage()
  }
  pdf.closePDF()
  print("OK demo generated from synthetic data only")
}

private struct CanvasBackground: View {
  var body: some View {
    ZStack {
      LinearGradient(
        colors: [
          Color(red: 0.04, green: 0.08, blue: 0.15), Color(red: 0.08, green: 0.17, blue: 0.29),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
      RadialGradient(
        colors: [.blue.opacity(0.52), .clear], center: .topTrailing, startRadius: 0, endRadius: 510)
      RadialGradient(
        colors: [.cyan.opacity(0.22), .clear], center: UnitPoint(x: 0.6, y: 1.12), startRadius: 0,
        endRadius: 340)
    }
  }
}
private struct Showcase: View {
  @ObservedObject var m: Model
  func feature(_ icon: String, _ title: String, _ copy: String) -> some View {
    HStack(spacing: 15) {
      Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Color.cyan).frame(width: 25)
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.system(size: 17, weight: .semibold))
        Text(copy).font(.system(size: 14)).foregroundStyle(.white.opacity(0.72))
      }
    }
  }
  var body: some View {
    ZStack {
      CanvasBackground()
      VStack(spacing: 24) {
        HStack(alignment: .firstTextBaseline) {
          Text("把屏幕留给正在做的事。").font(.system(size: 34, weight: .bold))
          Spacer()
          Text("Codex 专注栏    /    虚拟数据演示").font(.system(size: 14)).foregroundStyle(.cyan)
        }
        Comparison(m: m).scene(true)
        HStack(spacing: 0) {
          feature("questionmark.bubble", "先看等你回答的问题", "点「待看」，先处理提问，再看回复。")
          Spacer()
          feature("checklist", "把下一步留在会话旁", "悬停看标注，点数字继续处理待办。")
          Spacer()
          feature("arrow.down.to.line", "从运行中的会话里挑选", "勾选后加入，移出不会停止任务。")
        }.padding(.horizontal, 10)
      }.frame(width: 1088).foregroundStyle(.white)
    }.environment(\.colorScheme, .dark)
  }
}
private struct NotesShowcase: View {
  let title: String
  let text: String
  let items: [Todo]
  var body: some View {
    ZStack {
      CanvasBackground()
      HStack(spacing: 60) {
        VStack(alignment: .leading, spacing: 20) {
          Text("明天从哪里继续？").font(.system(size: 31, weight: .bold))
          Text("右键写下思路，悬停就能回顾。").font(.system(size: 16)).foregroundStyle(.white.opacity(0.75))
          NotePreview(text: text, items: items)
            .background(.black.opacity(0.36), in: RoundedRectangle(cornerRadius: 17))
          Text("松果笔记   /   虚拟数据演示").font(.caption).foregroundStyle(.white.opacity(0.6))
        }.foregroundStyle(.white)
        NoteEditor(title: title, initial: text, items: items, finish: { _ in })
          .background(
            Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 20))
      }
    }.environment(\.colorScheme, .dark)
  }
}

// The project tree and chat canvas below are illustrations. The lower panel uses the actual BarView.
private struct Comparison: View {
  @ObservedObject var m: Model
  let projects = [
    "北岸地图", "松果笔记", "风铃日历", "山雀相册", "海盐工作室", "纸飞机", "一页读书", "咖啡豆档案", "雨声电台", "灯塔看板", "青苔花园", "拾光小店",
  ]
  var tree: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(projects, id: \.self) { project in
        HStack(spacing: 7) {
          Image(systemName: "folder").font(.system(size: 12)).foregroundStyle(.white.opacity(0.64))
          Text(project).fontWeight(.medium)
        }.frame(height: 19)
        ForEach(m.chats.filter { $0.project == project }) { item in
          HStack(spacing: 7) {
            ConversationMark(m: m, id: item.id, state: m.states[item.id] ?? .idle).scaleEffect(0.95)
            Text(item.title).foregroundStyle(.white.opacity(0.8))
            Spacer()
            Text(item.age).font(.system(size: 10)).foregroundStyle(.white.opacity(0.42))
          }.padding(.leading, 15).padding(.trailing, 6).frame(height: 21)
            .background(
              .white.opacity(item.id == m.focus.current ? 0.11 : 0),
              in: RoundedRectangle(cornerRadius: 6))
        }
      }
    }.font(.system(size: 13)).foregroundStyle(.white.opacity(0.9))
      .padding(.horizontal, 13).frame(width: 310, height: 540).background(Color(white: 0.137))
  }

  func work(_ after: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("让搜索结果支持键盘操作，选中文输入法候选词时别误开笔记。")
        .padding(.horizontal, 17).padding(.vertical, 12).background(
          .white.opacity(0.085), in: RoundedRectangle(cornerRadius: 17)
        )
        .frame(maxWidth: .infinity, alignment: .trailing)
      Spacer()
      Text("搜索页的键盘操作").font(.system(size: 21, weight: .semibold))
      Text("方向键已经能上下选择结果。输入法还在组词时，回车交给输入法处理。")
        .padding(.top, 10).foregroundStyle(.white.opacity(0.81))
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 8) {
          Image(systemName: "chevron.left.forwardslash.chevron.right")
          Text("SearchView.swift").fontWeight(.medium)
          Spacer()
          Image(systemName: "doc.on.doc")
        }.font(.system(size: 13)).foregroundStyle(.white.opacity(0.62)).padding(.bottom, 14)
        VStack(alignment: .leading, spacing: 6) {
          Text("guard !isComposing else { return .ignored }").foregroundStyle(
            Color(red: 0.67, green: 0.82, blue: 1))
          Text("switch key {").foregroundStyle(.white.opacity(0.9))
          Text("case .downArrow:  moveSelection(1)")
          Text("case .upArrow:    moveSelection(-1)")
          Text("default:          return .ignored")
          Text("}")
        }.font(.system(size: 14, design: .monospaced)).foregroundStyle(
          Color(red: 0.73, green: 0.89, blue: 0.84))
      }.padding(17).background(.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 13))
        .padding(.vertical, 17)
      HStack(spacing: 9) {
        Image(systemName: "terminal")
        Text("正在测试中文输入和空结果两种情况…")
      }.font(.system(size: 14)).foregroundStyle(.white.opacity(0.60))
      Spacer()
      VStack(alignment: .leading, spacing: 22) {
        Text("继续对话…").foregroundStyle(.white.opacity(0.48))
        HStack(spacing: 16) {
          Image(systemName: "plus")
          Label("本地", systemImage: "desktopcomputer").font(.system(size: 13))
          Spacer()
          Image(systemName: "mic")
          Image(systemName: "arrow.up.circle.fill").font(.system(size: 24))
        }.foregroundStyle(.white.opacity(0.76))
      }.padding(15).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.12)))
    }.font(.system(size: 16)).frame(width: after ? 790 : 648, height: 488).frame(
      width: after ? 880 : 778, height: 540)
  }
  func scene(_ after: Bool) -> some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        HStack(spacing: 7) {
          ForEach([Color.red, .yellow, .green], id: \.self) { color in
            Circle().fill(color.opacity(0.9)).frame(width: 10, height: 10)
          }
          Image(systemName: "sidebar.left").padding(.leading, 13)
          Image(systemName: "chevron.left").padding(.leading, 10)
          Image(systemName: "chevron.right").opacity(0.4)
          Spacer()
          Image(systemName: "square.and.pencil")
        }.padding(.horizontal, 16).frame(width: after ? 208 : 310, height: 40).background(
          after ? Color.clear : Color(white: 0.137))
        HStack(spacing: 10) {
          Text("松果笔记").foregroundStyle(.white.opacity(0.58))
          Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
          Text("搜索页的键盘操作").fontWeight(.medium)
          Spacer()
          Image(systemName: "ellipsis")
          Image(systemName: "sidebar.right").padding(.leading, 10)
        }.padding(.horizontal, 22)
      }.frame(height: 40).font(.system(size: 14))
      HStack(spacing: 0) {
        if after {
          BarView(m: m).frame(width: 285, height: m.barHeight)
            .background(
              Color(red: 0.105, green: 0.155, blue: 0.227), in: RoundedRectangle(cornerRadius: 24)
            )
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.16)))
            .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
            .scaleEffect(0.64, anchor: .top)
            .frame(width: 208, height: 540, alignment: .top)
            .offset(y: 24)
        } else {
          tree
        }
        work(after)
      }
    }.frame(width: 1088).background(Color(white: 0.098)).clipShape(
      RoundedRectangle(cornerRadius: 18)
    )
    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.13)))
  }
  var selection: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        Label("选择专注会话", systemImage: "plus.circle").font(.system(size: 19, weight: .semibold))
        Text("已选 5 条，按勾选顺序排列").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
      }.frame(width: 234, alignment: .leading)
      let options = Array(m.chats.prefix(8))
      VStack(alignment: .leading, spacing: 13) {
        ForEach(0..<2, id: \.self) { i in
          HStack(spacing: 0) {
            ForEach(options[(i * 4)..<(i * 4 + 4)]) { chat in
              let on = m.draft.contains(chat.id)
              HStack(spacing: 7) {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 16))
                  .foregroundStyle(on ? Color.cyan : Color.white.opacity(0.4))
                Text(chat.title).font(.system(size: 14)).foregroundStyle(
                  .white.opacity(on ? 0.96 : 0.55))
              }.frame(width: 181, alignment: .leading)
            }
          }
        }
      }
      Spacer()
      Text("完成").font(.system(size: 14, weight: .medium)).padding(.horizontal, 16).padding(
        .vertical, 7
      )
      .background(.blue, in: Capsule())
    }.padding(.horizontal, 19).frame(height: 86).background(
      .white.opacity(0.065), in: RoundedRectangle(cornerRadius: 15))
  }
  func caption(_ after: Bool) -> some View {
    HStack(spacing: 13) {
      Text(after ? "AFTER" : "BEFORE").font(.system(size: 14, weight: .bold, design: .rounded))
        .tracking(1.6)
        .foregroundStyle(after ? Color.cyan : Color.white.opacity(0.7))
      Text(after ? "只看今天要推进的 5 条对话" : "工作区里，太多项目同时在跑").font(.system(size: 21, weight: .semibold))
      Spacer()
    }.padding(.bottom, 11)
  }
  var body: some View {
    ZStack {
      CanvasBackground()
      VStack(spacing: 0) {
        HStack {
          Text("Attention Is All You Need").font(.system(size: 40, weight: .bold))
          Spacer()
          Label("Codex 专注栏", systemImage: "rectangle.leftthird.inset.filled").foregroundStyle(.cyan)
            .font(.system(size: 18, weight: .semibold))
        }
        Text("你的注意力也需要集中，才能办大事。").font(.system(size: 19, weight: .medium))
          .foregroundStyle(.white.opacity(0.82)).frame(maxWidth: .infinity, alignment: .leading)
          .padding(.top, 4).padding(.bottom, 22)
        caption(false)
        scene(false)
        selection.padding(.vertical, 17)
        caption(true)
        scene(true)
        HStack {
          Text("其他项目继续运行。哪些对话留在眼前，由你自己选。").font(.system(size: 14))
          Spacer()
          Text("场景示意  ·  全部为虚拟数据").font(.system(size: 12))
        }.foregroundStyle(.white.opacity(0.67)).padding(.top, 16)
      }.frame(width: 1088).foregroundStyle(.white)
    }.environment(\.colorScheme, .dark)
  }
}

// Render only synthetic data. Keep the example independent of the user's app state.
func renderReviewExample(_ dir: String) {
  let m = Model()
  let titles = [
    ("搜索页的键盘操作", "松果笔记"), ("生成封面预览", "海盐工作室"), ("同步阅读进度", "一页读书"), ("空状态插画选哪一版", "纸飞机"),
    ("离线地图切片", "北岸地图"),
  ]
  m.chats = titles.enumerated().map { idx, pair in
    Chat(
      id: UUID().uuidString, title: pair.0, project: pair.1,
      updated: Date().addingTimeInterval(Double(-60 * idx)), path: "")
  }
  m.pinned = Array(m.chats.prefix(3).map(\.id))
  m.lockedLayout = .full
  m.quota = Quota(hidden: ["codex", "antigravity"])
  m.states = Dictionary(uniqueKeysWithValues: m.pinned.map { ($0, Activity.working) })
  m.updateRuns(
    m.chats.enumerated().map {
      RunningEntry(chat: $0.element, waiting: $0.offset == 3, turn: "sample")
    })
  let example = ZStack {
    CanvasBackground()
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .firstTextBaseline) {
        Text("5 条在跑，3 条已在专注栏。").font(.system(size: 31, weight: .bold))
        Spacer()
        Text("Codex 专注栏    /    虚拟数据演示").font(.system(size: 13)).foregroundStyle(.cyan)
      }
      Text("清单只列出另外 2 条。勾选想跟进的会话，点「加入」就能接着看。")
        .font(.system(size: 16)).foregroundStyle(.white.opacity(0.78)).padding(.top, 9)
      HStack(alignment: .bottom, spacing: 28) {
        BarView(m: m).frame(width: 285, height: m.barHeight)
          .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 24))
          .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.16)))
        Image(systemName: "arrow.right").font(.system(size: 24, weight: .medium))
          .foregroundStyle(.cyan).padding(.bottom, 10)
        RunningReview(m: m, snapshot: m.availableRuns, close: {})
          .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
          .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.15)))
      }.frame(maxWidth: .infinity).padding(.vertical, 26)
      Label("移出会话不会停止任务。点错了，6 秒内可以撤销。", systemImage: "minus.circle")
        .font(.system(size: 14)).foregroundStyle(.white.opacity(0.76))
    }.frame(width: 780).foregroundStyle(.white)
  }.environment(\.colorScheme, .dark)
  render(example, NSSize(width: 900, height: 500), dir + "/running-preview.png")
}
