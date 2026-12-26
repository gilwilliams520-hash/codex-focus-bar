import AppKit
import SwiftUI

extension Model {
  func readNotes() {
    notes = preferences.dictionary(forKey: "conversationNotes") as? [String: String] ?? [:]
  }
  func saveNote(_ id: String, _ text: String) {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    notes[id] = value.isEmpty ? nil : value
    preferences.set(notes, forKey: "conversationNotes")
  }
}

struct NoteEditor: View {
  let title: String
  let initial: String
  let finish: ((String, [Todo])?) -> Void
  @State private var rows: [Todo]
  let hadItems: Bool
  @State private var draft: String
  @FocusState private var typing: Bool
  init(title: String, initial: String, items: [Todo], finish: @escaping ((String, [Todo])?) -> Void)
  {
    self.title = title
    self.initial = initial
    self.finish = finish
    hadItems = !items.isEmpty
    _rows = State(initialValue: items.isEmpty ? [Todo(text: "")] : items)
    _draft = State(initialValue: initial)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label(title, systemImage: "note.text").font(.headline).lineLimit(1)
      ZStack(alignment: .topLeading) {
        TextEditor(text: $draft).font(.system(size: 14)).scrollContentBackground(.hidden)
          .focused($typing).padding(8)
        if draft.isEmpty {
          Text("记下想法，或下次从哪里继续…").foregroundStyle(.secondary)
            .padding(.leading, 13).padding(.top, 9).allowsHitTesting(false)
        }
      }.background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
          RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.12)).allowsHitTesting(
            false)
        )
        .frame(height: 110)
      TodoList(rows: $rows)
      HStack {
        Text("仅保存在本机").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("取消") { finish(nil) }.keyboardShortcut(.cancelAction)
        let empty =
          draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && Todo.clean(rows).isEmpty
        Button(empty && (!initial.isEmpty || hadItems) ? "删除标注" : "保存") { finish((draft, rows)) }
          .keyboardShortcut(.return, modifiers: .command)
          .buttonStyle(.borderedProminent).disabled(initial.isEmpty && !hadItems && empty)
          .help("⌘ Return")
      }
    }.padding(16).frame(width: 390, height: 390)
      .onAppear { DispatchQueue.main.async { typing = true } }
  }
}
struct NotePreview: View {
  let text: String
  let items: [Todo]
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Label("会话标注", systemImage: "note.text").font(.caption.weight(.medium)).foregroundStyle(
        .secondary)
      let open = items.filter { !$0.done }
      if !text.isEmpty {
        Text(verbatim: text).font(.system(size: 14)).lineSpacing(3).lineLimit(
          items.isEmpty ? 12 : 5
        )
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
      }
      if !items.isEmpty {
        Divider()
        Text(open.isEmpty ? "已全部完成" : "待办 \(open.count) 项").font(.caption.weight(.medium))
          .foregroundStyle(.secondary)
        ForEach(open.prefix(5)) { row in
          HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: "circle").font(.system(size: 10))
            Text(verbatim: row.text).lineLimit(2).fixedSize(horizontal: false, vertical: true)
          }
        }
        if open.count > 5 {
          Text("还有 \(open.count-5) 项…").font(.caption).foregroundStyle(.secondary)
        }
      }
    }.frame(width: 242, alignment: .leading).padding(14)
      .foregroundStyle(Color(nsColor: .labelColor), Color(nsColor: .secondaryLabelColor))
      .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
  }
}

final class EditingPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}
extension Delegate {
  func placeNote(_ panel: NSPanel, at y: CGFloat) {
    let f = bar.frame
    guard let v = (bar.screen ?? NSScreen.main)?.visibleFrame else { return }
    let size = panel.frame.size
    let right = f.maxX + 8
    let left = f.minX - 8 - size.width
    let x = right + size.width <= v.maxX ? right : left
    panel.setFrameOrigin(
      NSPoint(
        x: max(v.minX, min(x, v.maxX - size.width)),
        y: max(v.minY, min(y - size.height + 24, v.maxY - size.height))))
  }
  func dismissPreview() {
    previewTask?.cancel()
    previewTask = nil
    hoverID = nil
    preview?.orderOut(nil)
    preview = nil
  }
  func hoverNote(_ id: String, _ inside: Bool) {
    if !inside {
      if hoverID == id { dismissPreview() }
      return
    }
    dismissPreview()
    guard editor == nil, reviewPanel == nil, m.hasNote(id) else { return }
    let text = m.notes[id] ?? ""
    hoverID = id
    let job = DispatchWorkItem { [weak self] in
      guard let self, self.inCodex, self.bar.isVisible, self.hoverID == id,
        self.editor == nil, self.reviewPanel == nil, (self.m.notes[id] ?? "") == text,
        !self.m.collapsed,
        self.bar.frame.contains(NSEvent.mouseLocation)
      else { return }
      let host = NSHostingView(rootView: NotePreview(text: text, items: self.m.lists[id] ?? []))
      let panel = BarPanel(
        contentRect: NSRect(origin: .zero, size: host.fittingSize),
        styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
      panel.isReleasedWhenClosed = false
      panel.ignoresMouseEvents = true
      panel.hidesOnDeactivate = false
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.level = .floating
      panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
      panel.contentView = host
      self.preview = panel
      self.placeNote(panel, at: NSEvent.mouseLocation.y)
      panel.orderFrontRegardless()
    }
    previewTask = job
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.33, execute: job)
  }
  func editNote(_ id: String) {
    closeRunning()
    dismissPreview()
    if let editor {
      editor.makeKeyAndOrderFront(nil)
      return
    }
    let panel = EditingPanel(
      contentRect: NSRect(x: 0, y: 0, width: 390, height: 390),
      styleMask: [.nonactivatingPanel, .titled, .closable], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.becomesKeyOnlyIfNeeded = false
    panel.title = "标注与待办"
    panel.level = .floating
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    let edit = NoteEditor(
      title: m.chat(id)?.title ?? "会话标注", initial: m.notes[id] ?? "", items: m.lists[id] ?? []
    ) { [weak self] result in
      guard let self else { return }
      if let result {
        self.m.saveNote(id, result.0)
        self.m.saveList(id, result.1)
      }
      self.closeNote()
    }
    panel.contentView = NSHostingView(rootView: edit)
    editor = panel
    panel.delegate = self
    placeNote(panel, at: bar.frame.maxY - 32)
    panel.makeKeyAndOrderFront(nil)
  }
  func closeNote() {
    editor?.orderOut(nil)
    editor = nil
    dismissPreview()
  }
}
