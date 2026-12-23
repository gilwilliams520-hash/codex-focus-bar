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
  checkFocus()
  try checkQuestions()
  try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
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
  ]
  for (title, project, seconds) in extra {
    let chat = Chat(
      id: UUID().uuidString, title: title, project: project,
      updated: now.addingTimeInterval(-Double(seconds)), path: "")
    m.chats.append(chat)
    m.states[chat.id] = .working
  }
  m.chats.sort { $0.updated > $1.updated }
  precondition(m.draft == m.pinned && m.pinned.count == 5 && m.chats.count == 10)
  precondition(m.chats.filter { m.pinned.contains($0.id) }.map(\.id) == m.draft)
  render(Comparison(m: m), NSSize(width: 1086, height: 760), dir + "/before-after.png")
  render(SelectionShowcase(m: m), NSSize(width: 1000, height: 660), dir + "/selection.png")
  render(Showcase(m: m), NSSize(width: 900, height: 536), dir + "/overview.png")
  render(
    NotesShowcase(title: a[0].title, text: sample, items: tasks), NSSize(width: 900, height: 500),
    dir + "/notes.png")
  var page = CGRect(x: 0, y: 0, width: 900, height: 536)
  guard
    let pdf = CGContext(
      URL(fileURLWithPath: dir + "/Codex-Focus-Bar.pdf") as CFURL, mediaBox: &page, nil)
  else { throw LocalError("无法创建 PDF") }
  for name in ["before-after", "selection", "overview", "notes"] {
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
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 22) {
          Label("CODEX  FOCUS  BAR", systemImage: "rectangle.leftthird.inset.filled")
            .font(.system(size: 14, weight: .semibold, design: .rounded)).tracking(1.8)
            .foregroundStyle(.cyan)
          Text("Codex 专注栏").font(.system(size: 50, weight: .bold))
          Text("只看手上这几个会话。").font(.system(size: 22)).padding(.top, -16)
          Spacer()
          feature("questionmark.bubble", "先看等你回答的问题", "一个入口，依次打开提问和待看回复。")
          feature("checklist", "把下一步留在会话旁", "悬停看标注，点数字继续处理待办。")
          feature("macwindow", "跟随 Codex 自动显隐", "切到其他应用，专注栏就让出屏幕。")
          Spacer()
          Text("macOS 26+   /   Apple Silicon     ·     虚拟数据演示").font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.6))
        }.foregroundStyle(.white).frame(height: 416)
        Spacer()
        BarView(m: m).frame(width: 285, height: 347 + m.quotaHeight)
          .background(.black.opacity(0.34), in: RoundedRectangle(cornerRadius: 24))
          .shadow(color: .black.opacity(0.2), radius: 20, y: 12)
          .scaleEffect(1.09).padding(.trailing, 17)
      }.padding(.horizontal, 65)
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

// The project tree and chat canvas below are illustrations. The right panel uses the actual BarView.
private struct Comparison: View {
  @ObservedObject var m: Model
  let projects = [
    "北岸地图", "松果笔记", "风铃日历", "山雀相册", "海盐工作室", "纸飞机", "一页读书", "咖啡豆档案", "雨声电台", "灯塔看板", "青苔花园", "拾光小店",
  ]
  var tree: some View {
    VStack(alignment: .leading, spacing: 0) {
      Label("新建会话", systemImage: "square.and.pencil").frame(height: 23)
      Label("搜索", systemImage: "magnifyingglass").frame(height: 23)
      Text("项目").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.5))
        .frame(height: 23)
      ForEach(projects, id: \.self) { project in
        HStack(spacing: 7) {
          Image(systemName: "folder").frame(width: 13)
          Text(project).fontWeight(.medium)
        }.frame(height: 19)
        ForEach(m.chats.filter { $0.project == project }) { item in
          HStack(spacing: 6) {
            ConversationMark(m: m, id: item.id, state: m.states[item.id] ?? .idle).scaleEffect(0.89)
            Text(item.title).foregroundStyle(.white.opacity(0.80))
            Spacer()
          }.padding(.leading, 15).frame(height: 20)
            .background(
              .white.opacity(item.id == m.focus.current ? 0.1 : 0),
              in: RoundedRectangle(cornerRadius: 5))
        }
      }
      Spacer(minLength: 0)
    }.font(.system(size: 12)).foregroundStyle(.white.opacity(0.86)).padding(.horizontal, 12)
      .frame(width: 264, height: 504).background(Color(white: 0.135))
  }
  var work: some View {
    VStack(alignment: .leading, spacing: 15) {
      Text("搜索页的键盘操作").font(.headline)
      Divider()
      Text("让搜索结果支持键盘选择。").font(.system(size: 12)).padding(9).background(
        .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
      Text("方向键已接入搜索列表，接下来检查中文输入法的回车行为。").font(.system(size: 12)).lineSpacing(5)
      VStack(alignment: .leading, spacing: 8) {
        Text("SearchView.swift").foregroundStyle(.white.opacity(0.6))
        Text("case .downArrow:").foregroundStyle(.cyan)
        Text("    moveSelection(1)")
        Text("case .upArrow:").foregroundStyle(.cyan)
        Text("    moveSelection(-1)")
      }.font(.system(size: 11, design: .monospaced)).padding(10).background(
        .black.opacity(0.25), in: RoundedRectangle(cornerRadius: 9))
      Spacer()
      HStack {
        Text("继续对话…")
        Spacer()
        Image(systemName: "arrow.up.circle.fill")
      }.foregroundStyle(.white.opacity(0.52)).padding(12).background(
        .white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13))
    }.padding(14).frame(width: 225, height: 504).foregroundStyle(.white.opacity(0.68))
  }
  func scene(_ after: Bool) -> some View {
    VStack(spacing: 0) {
      HStack(spacing: 6) {
        ForEach([Color.red, .yellow, .green], id: \.self) { color in
          Circle().fill(color.opacity(0.82)).frame(width: 9, height: 9)
        }
        Image(systemName: "sidebar.left").padding(.leading, 9)
        Spacer()
        Text("Codex").font(.system(size: 13, weight: .medium))
        Spacer()
        Image(systemName: "ellipsis").frame(width: 68, alignment: .trailing)
      }.padding(.horizontal, 14).frame(height: 33).background(Color(white: 0.135))
      HStack(spacing: 0) {
        if !after { tree } else { Spacer() }
        work
      }.frame(width: 489, height: 504)
    }.frame(width: 489).background(Color(white: 0.095)).clipShape(
      RoundedRectangle(cornerRadius: 15)
    )
    .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.14)))
    .overlay(alignment: .leading) {
      if after {
        BarView(m: m).frame(width: 285, height: 347 + m.quotaHeight)
          .background(
            Color(red: 0.09, green: 0.16, blue: 0.26).opacity(0.97),
            in: RoundedRectangle(cornerRadius: 24)
          )
          .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.18)))
          .shadow(color: .black.opacity(0.4), radius: 15, y: 8).scaleEffect(0.89, anchor: .leading)
          .padding(.leading, 10).offset(y: -45)
      }
    }
  }
  func side(_ after: Bool) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        Text(after ? "AFTER" : "BEFORE").font(.system(size: 12, weight: .bold, design: .rounded))
          .tracking(1.3)
          .foregroundStyle(after ? Color.cyan : Color.white.opacity(0.66))
        Text(after ? "只看今天要推进的 5 条对话" : "工作区里，太多项目同时在跑").font(.system(size: 18, weight: .semibold))
      }
      scene(after)
    }
  }
  var body: some View {
    ZStack {
      CanvasBackground()
      VStack(spacing: 0) {
        HStack {
          Text("Attention Is All You Need").font(.system(size: 38, weight: .bold))
          Spacer()
          Label("Codex 专注栏", systemImage: "rectangle.leftthird.inset.filled").foregroundStyle(.cyan)
            .font(.headline)
        }
        Text("你的注意力也需要集中，才能办大事。").font(.system(size: 19, weight: .medium)).foregroundStyle(
          .white.opacity(0.82)
        ).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 3).padding(.bottom, 22)
        HStack(spacing: 30) {
          side(false)
          side(true)
        }
        HStack {
          Text("其他项目继续运行。哪些对话留在眼前，由你自己选。").font(.system(size: 14))
          Spacer()
          Text("场景示意  ·  全部为虚拟数据").font(.system(size: 12))
        }.foregroundStyle(.white.opacity(0.67)).padding(.top, 17)
      }.frame(width: 1008).foregroundStyle(.white)
    }.environment(\.colorScheme, .dark)
  }
}

private struct SelectionShowcase: View {
  @ObservedObject var m: Model
  func step(_ number: String, _ title: String, _ caption: String) -> some View {
    HStack(alignment: .top, spacing: 15) {
      Text(number).font(.system(size: 15, weight: .semibold, design: .monospaced)).foregroundStyle(
        .cyan
      ).padding(.top, 3)
      VStack(alignment: .leading, spacing: 7) {
        Text(title).font(.system(size: 18, weight: .semibold))
        Text(caption).font(.system(size: 15)).lineSpacing(4).foregroundStyle(.white.opacity(0.72))
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
  var body: some View {
    ZStack {
      CanvasBackground()
      HStack(spacing: 38) {
        VStack(alignment: .leading, spacing: 28) {
          Label("CODEX  FOCUS  BAR", systemImage: "checkmark.square").tracking(1.6).foregroundStyle(
            .cyan
          ).font(.system(size: 14, weight: .semibold))
          Text("今天，推进哪几条？").font(.system(size: 33, weight: .bold))
          step("01", "点「＋」找会话", "从最近更新的会话里，按项目名或对话标题搜索。")
          step("02", "只勾选今天要跟进的", "比如同属「松果笔记」的搜索和同步，可以同时选。地图切片还在跑，先留在后台。")
          step("03", "按自己的顺序排", "先勾选的排在前面。点「完成」后，随时可以右键调整。")
          Text("选择会话  /  虚拟数据演示").font(.caption).foregroundStyle(.white.opacity(0.6))
        }.foregroundStyle(.white).frame(width: 332, alignment: .leading)
        ChooseView(m: m).frame(width: 530, height: 592)
          .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
          .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.16)))
          .shadow(color: .black.opacity(0.24), radius: 18, y: 12)
      }
    }.environment(\.colorScheme, .dark)
  }
}
