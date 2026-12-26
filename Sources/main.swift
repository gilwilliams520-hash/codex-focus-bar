import AppKit
import SwiftUI

final class BarPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}
final class Host<T: View>: NSHostingView<T> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let m = Model()
  var item: NSStatusItem!
  var bar: BarPanel!
  var chooser: NSPanel!
  var reviewPanel: EditingPanel?
  var editor: EditingPanel?
  var preview: BarPanel?
  var previewTask: DispatchWorkItem?
  var hoverID: String?
  var timer: Timer?
  var previous: NSRunningApplication?
  var shown = true
  var control: CFMessagePort?
  var opening = false
  var lastPress: TimeInterval = 0
  var inCodex: Bool {
    NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.openai.codex"
  }
  @objc func visibility() {
    let active = inCodex
    let visible = shown && active && !m.picker
    if !visible {
      closeRunning()
      dismissPreview()
      if editor?.isVisible == true { editor?.orderOut(nil) }
    } else if let editor, !editor.isVisible {
      editor.makeKeyAndOrderFront(nil)
    }
    if visible != bar.isVisible {
      if visible {
        m.updateQuota()
        bar.orderFrontRegardless()
        m.refresh()
      } else {
        bar.orderOut(nil)
      }
    }
    if m.picker && active && !chooser.isVisible {
      m.picker = false
      visibility()
    }
  }
  func request(_ action: String) -> String {
    if action == "status" {
      return
        "ready front=\(inCodex) visible=\(bar.isVisible) pinned=\(m.pinned.count) pending=\(m.count) questions=\(m.unanswered.count) back=\(m.previousChat != nil) next=\(m.nextChat != nil) usage=\(Quota.Kind.allCases.filter{m.quota.valid($0,Date())}.count) resume=\(m.focus.resume != nil)"
    }
    guard inCodex, !m.picker, editor == nil, reviewPanel == nil else { return "inactive" }
    guard !opening, ProcessInfo.processInfo.systemUptime - lastPress > 0.22 else { return "busy" }
    let target: Chat?
    switch action {
    case "toggle-previous": target = m.previousChat
    case "next-completed": target = m.nextChat
    default: return "unknown"
    }
    guard let target else { return "empty" }
    lastPress = ProcessInfo.processInfo.systemUptime
    open(target, returning: action == "toggle-previous")
    return "opening"
  }
  func listen() {
    var context = CFMessagePortContext(
      version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil,
      copyDescription: nil)
    control = CFMessagePortCreateLocal(
      nil, "io.github.gilwilliams520-hash.codex-focus-bar.control" as CFString,
      { _, _, data, info in
        guard let data, let info, CFDataGetLength(data) < 64 else { return nil }
        let owner = Unmanaged<Delegate>.fromOpaque(info).takeUnretainedValue()
        let reply = owner.request(String(decoding: data as Data, as: UTF8.self))
        return Unmanaged.passRetained(Data(reply.utf8) as CFData)
      }, &context, nil)
    guard let control else {
      NSApp.terminate(nil)
      return
    }
    CFRunLoopAddSource(
      CFRunLoopGetMain(), CFMessagePortCreateRunLoopSource(nil, control, 0), .commonModes)
  }
  func applicationDidFinishLaunching(_ n: Notification) {
    if let idx = CommandLine.arguments.firstIndex(of: "--demo") {
      guard CommandLine.arguments.count > idx + 1 else { exit(64) }
      NSApp.appearance = NSAppearance(named: .darkAqua)
      do {
        try check(CommandLine.arguments[idx + 1])
        exit(0)
      } catch {
        print(error)
        exit(1)
      }
    }
    m.annotate = { [weak self] id in self?.editNote(id) }
    m.noteHover = { [weak self] id, inside in self?.hoverNote(id, inside) }
    m.onSize = { [weak self] in
      self?.dismissPreview()
      self?.resize()
    }
    m.reviewRunning = { [weak self] in self?.showRunning() }
    m.choose = { [weak self] in self?.showPicker() }
    m.closePicker = { [weak self] in self?.closePicker() }
    m.hide = { [weak self] in self?.toggleBar() }
    m.goBack = { [weak self] in
      guard let self, let target = self.m.previousChat else { return }
      self.open(target, returning: true)
    }
    m.jump = { [weak self] chat in self?.open(chat) }
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.image = NSImage(
      systemSymbolName: "rectangle.leftthird.inset.filled", accessibilityDescription: "Codex 专注栏")
    item.button?.toolTip = "Codex 专注栏"
    let menu = NSMenu()
    func add(_ s: String, _ sel: Selector) {
      let x = menu.addItem(withTitle: s, action: sel, keyEquivalent: "")
      x.target = self
    }
    add("隐藏专注栏", #selector(toggleBar))
    add("选择会话…", #selector(showPicker))
    add("移回屏幕左侧", #selector(resetFrame))
    let widths = NSMenu()
    for width in RailLayout.allCases {
      let option = widths.addItem(
        withTitle: width.name, action: #selector(selectWidth(_:)), keyEquivalent: "")
      option.target = self
      option.representedObject = width.rawValue
    }
    menu.addItem(withTitle: "锁定专注栏宽度", action: nil, keyEquivalent: "").submenu = widths
    widthMenu = widths
    menu.addItem(.separator())
    add("AI Usage 缺少 Gemini 时调用 agy", #selector(toggleGemini(_:)))
    menu.items.last?.state = m.preferences.bool(forKey: GeminiFallback.key) ? .on : .off
    menu.addItem(.separator())
    add("退出专注栏", #selector(quit))
    item.menu = menu
    let mainMenu = NSMenu()
    let root = mainMenu.addItem(withTitle: "编辑", action: nil, keyEquivalent: "")
    let edit = NSMenu(title: "编辑")
    for (title, selector, key) in [
      ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a"),
      ("撤销", "undo:", "z"),
    ] {
      edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
    }
    root.submenu = edit
    NSApp.mainMenu = mainMenu
    bar = BarPanel(
      contentRect: NSRect(x: 0, y: 0, width: 285, height: 150),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    bar.title = "Codex 专注栏"
    bar.isOpaque = false
    bar.backgroundColor = .clear
    bar.hasShadow = true
    bar.isReleasedWhenClosed = false
    bar.acceptsMouseMovedEvents = true
    bar.hidesOnDeactivate = false
    bar.level = .floating
    bar.isFloatingPanel = true
    bar.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    let host = Host(rootView: BarView(m: m))
    host.sizingOptions = []
    bar.contentView = host
    chooser = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 530, height: 592),
      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    chooser.title = "Codex 专注栏"
    chooser.isReleasedWhenClosed = false
    chooser.hidesOnDeactivate = true
    chooser.level = .floating
    chooser.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    chooser.minSize = NSSize(width: 455, height: 410)
    chooser.delegate = self
    let selectionHost = NSHostingView(rootView: ChooseView(m: m))
    selectionHost.sizingOptions = []
    chooser.contentView = selectionHost
    m.start()
    if let pos = UserDefaults.standard.string(forKey: "topLeft") {
      bar.setFrameTopLeftPoint(NSPointFromString(pos))
      resize()
    } else {
      resetFrame()
    }
    bar.delegate = self
    listen()
    let center = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
      NSWorkspace.didUnhideApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
    ] {
      center.addObserver(self, selector: #selector(visibility), name: name, object: nil)
    }
    visibility()
    if m.pinned.isEmpty && inCodex { showPicker() }
    var quotaTick = 0
    timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
      guard let self else { return }
      self.visibility()
      quotaTick = (quotaTick + 1) % 5
      if quotaTick == 0 && self.bar.isVisible { self.m.updateQuota() }
      if !self.m.picker || self.m.firstReadFailure != nil { self.m.refresh(force: false) }
    }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
  }
  @objc func woke() { m.refresh() }
  func applicationDidChangeScreenParameters(_ notification: Notification) {
    if bar != nil { resize() }
  }
  func windowDidMove(_ n: Notification) {
    if (n.object as? NSWindow) === bar {
      UserDefaults.standard.set(
        NSStringFromPoint(NSPoint(x: bar.frame.minX, y: bar.frame.maxY)), forKey: "topLeft")
    }
  }
  weak var widthMenu: NSMenu?
  @objc func selectWidth(_ sender: NSMenuItem) {
    guard let key = sender.representedObject as? String, let width = RailLayout(rawValue: key)
    else { return }
    m.setLayout(width)
  }
  func resize() {
    let f = bar.frame
    let visible = (NSScreen.screens.first { $0.visibleFrame.intersects(f) } ?? NSScreen.main)!
      .visibleFrame
    for option in widthMenu?.items ?? [] {
      option.state = (option.representedObject as? String) == m.lockedLayout?.rawValue ? .on : .off
    }
    let width = m.layout.width
    let h = min(visible.height - 24, m.barHeight)
    let x = max(visible.minX, min(f.minX, visible.maxX - width))
    let y = max(visible.minY, min(f.maxY - h, visible.maxY - h))
    bar.setFrame(NSRect(x: x, y: y, width: width, height: h), display: true)
    bar.invalidateShadow()
  }
  @objc func resetFrame() {
    let v = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)!
      .visibleFrame
    bar.setFrameTopLeftPoint(NSPoint(x: v.minX + 16, y: v.maxY - 90))
    resize()
    if !shown { toggleBar() }
  }
  @objc func toggleBar() {
    shown.toggle()
    if shown { resize() }
    visibility()
    item.menu?.items.first?.title = shown ? "隐藏专注栏" : "显示专注栏"
  }
  @objc func showPicker() {
    closeRunning()
    dismissPreview()
    if editor != nil {
      editor?.makeKeyAndOrderFront(nil)
      return
    }
    if !shown { toggleBar() }
    if !m.picker {
      m.draft = m.pinned
      m.query = ""
      m.picker = true
      m.refresh()
      previous = NSWorkspace.shared.frontmostApplication
      chooser.center()
    }
    bar.orderOut(nil)
    NSApp.activate()
    chooser.makeKeyAndOrderFront(nil)
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if sender === reviewPanel {
      closeRunning()
      return false
    }
    if sender === editor {
      closeNote()
      return false
    }
    if sender === chooser {
      closePicker()
      return false
    }
    return true
  }
  func closePicker() {
    m.picker = false
    chooser.orderOut(nil)
    visibility()
    if previous?.bundleIdentifier != Bundle.main.bundleIdentifier {
      previous?.activate(options: [])
    }
  }
  func open(_ chat: Chat, returning: Bool = false) {
    closeRunning()
    if let editor {
      editor.makeKeyAndOrderFront(nil)
      return
    }
    dismissPreview()
    guard !opening, let url = chat.link else { return }
    if m.picker { closePicker() }
    let workspace = NSWorkspace.shared
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex")
      .first
    guard
      let app = running?.bundleURL
        ?? workspace.urlForApplication(withBundleIdentifier: "com.openai.codex")
    else {
      alert("没有找到 Codex。")
      return
    }
    running?.unhide()
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    let interrupted =
      !returning && (m.unanswered.contains(chat.id) || m.focus.ids.contains(chat.id))
    opening = true
    let stamp = m.focus.stamps[chat.id]
    workspace.open([url], withApplicationAt: app, configuration: config) { [weak self] _, err in
      DispatchQueue.main.async {
        guard let self else { return }
        self.opening = false
        if let err {
          self.alert(err.localizedDescription)
          return
        }
        guard self.m.pinned.contains(chat.id) else { return }
        if let old = self.m.focus.current, old != chat.id, self.m.focus.ids.contains(old),
          self.viewing == old
        {
          self.m.focus.seen(old)
        }
        self.m.focus.arrive(chat.id, interrupting: interrupted)
        self.viewing = chat.id
        self.settle(stamp)
      }
    }
  }
  var viewing: String?
  func settle(_ stamp: String?) {
    guard let id = viewing, m.focus.ids.contains(id) else {
      viewing = nil
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
      guard let self, self.viewing == id else { return }
      self.viewing = nil
      if self.inCodex && self.m.focus.current == id && self.m.focus.stamps[id] == stamp {
        self.m.focus.seen(id)
      }
    }
  }
  func alert(_ message: String) {
    let a = NSAlert()
    a.messageText = "无法打开会话"
    a.informativeText = message
    a.runModal()
  }
  @objc func toggleGemini(_ sender: NSMenuItem) {
    let enabled = sender.state != .on
    sender.state = enabled ? .on : .off
    m.preferences.set(enabled, forKey: GeminiFallback.key)
    m.geminiCache = nil
    m.nextGemini = .distantPast
    m.updateQuota()
  }
  @objc func quit() { NSApp.terminate(nil) }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    if !shown { toggleBar() }
    if m.pinned.isEmpty { showPicker() } else { visibility() }
    return true
  }
}
let app = NSApplication.shared
let delegate = Delegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
