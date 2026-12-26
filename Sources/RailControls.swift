import AppKit
import SwiftUI

struct RailTools: View {
  @ObservedObject var m: Model
  var compact: Bool { m.layout == .compact }
  var body: some View {
    HStack(spacing: compact ? 0 : 3) {
      HStack(spacing: 0) {
        SmallButton(
          icon: m.focus.resume == nil ? "arrow.uturn.backward" : "bookmark.fill",
          tip: m.focus.resume == nil ? "返回上一条 · 遥控器左键" : "续看 · " + (m.previousChat?.title ?? ""),
          action: m.goBack
        )
        .disabled(m.previousChat == nil)
        Rectangle().fill(.secondary.opacity(0.3)).frame(width: 1, height: 13)
        Button {
          if let c = m.nextChat { m.jump(c) }
        } label: {
          Text(compact ? String(m.count) : "待看 \(m.count)")
            .monospacedDigit().font(.system(size: 12, weight: .medium))
            .padding(.horizontal, compact ? 8 : 10).frame(height: 26)
            .foregroundStyle(
              m.nextChat == nil ? Color(nsColor: .labelColor) : Color(nsColor: .systemBlue)
            )
            .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(m.nextChat == nil)
          .help("下一条待看 · 优先等你回答的会话 · 遥控器右键")
          .accessibilityLabel("待看 \(m.count) 条")
      }.padding(.leading, 3).background(.primary.opacity(0.08), in: Capsule()).fixedSize()
      DragArea().frame(minWidth: 0, maxWidth: .infinity, maxHeight: 28).layoutPriority(-1)
      if m.locked && !m.pinned.isEmpty && !m.collapsed { WidthToggle(m: m) }
      RailPin(m: m)
      Menu {
        Button(m.collapsed ? "展开会话列表" : "收起会话列表", action: m.fold)
        Button("隐藏专注栏", action: m.hide)
      } label: {
        Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).frame(
          width: 26, height: 26
        ).contentShape(Rectangle())
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("更多操作 · 也可双击横条收放列表")
    }.padding(.horizontal, compact ? 7 : 12).frame(height: m.headerHeight - RailGrip.height)
  }
}

struct ManageRail: View {
  static let height: CGFloat = 40
  @ObservedObject var m: Model
  var compact: Bool { m.layout == .compact }
  var body: some View {
    let count = m.availableRuns.count
    VStack(spacing: 0) {
      Divider().padding(.horizontal, compact ? 9 : 14)
      HStack(spacing: 4) {
        if let last = m.removals.last {
          Text("已移出 · " + last.title).foregroundStyle(.secondary).lineLimit(1)
          Spacer(minLength: 1)
          Button("撤销", action: m.undoRemove).foregroundStyle(Color(nsColor: .systemBlue))
            .fixedSize()
        } else {
          Button(action: m.choose) {
            HStack(spacing: 5) {
              Image(systemName: "plus")
              if !compact { Text("选择会话") }
            }.frame(minWidth: 26, minHeight: 28).contentShape(Rectangle())
          }.help("选择会话").accessibilityLabel("选择会话")
          Spacer(minLength: 1)
          if m.runsReady && count > 0 {
            Button(action: m.reviewRunning) {
              HStack(spacing: 4) {
                Image(systemName: "arrow.down.to.line")
                Text(compact ? "运行中 \(count)" : "加入运行中 \(count)").monospacedDigit()
              }.foregroundStyle(Color(nsColor: .systemBlue))
                .padding(.horizontal, 9).frame(height: 26)
                .background(Color(nsColor: .systemBlue).opacity(0.11), in: Capsule())
            }.help("先查看清单，勾选后加入")
          } else if !m.runsReady {
            Text("正在检查…").foregroundStyle(.secondary).help("正在读取 Codex 运行状态，暂不可用时自动重试")
          } else if !m.runs.isEmpty && m.runs.allSatisfy({ m.pinned.contains($0.id) }) {
            Label("已全部加入", systemImage: "checkmark").foregroundStyle(.secondary)
          } else {
            Text("暂无可加入").foregroundStyle(.secondary)
          }
        }
      }.buttonStyle(.plain).font(.system(size: 12, weight: .medium))
        .padding(.horizontal, compact ? 10 : 15).frame(maxHeight: .infinity)
    }.frame(height: Self.height)
  }
}

struct RemoveButton: View {
  @ObservedObject var m: Model
  let id: String
  var body: some View {
    SmallButton(icon: "minus.circle", tip: "仅从专注栏移出，不停止任务") { m.removeChat(id) }
      .accessibilityLabel("从专注栏移出")
      .foregroundStyle(.secondary)
      .onHover { if $0 { m.noteHover(id, false) } }
      .padding(.trailing, 6)
  }
}

struct RunningReview: View {
  @ObservedObject var m: Model
  let snapshot: [RunningEntry]
  let close: () -> Void
  @State private var chosen: Set<String>
  init(m: Model, snapshot: [RunningEntry], close: @escaping () -> Void) {
    self.m = m
    self.snapshot = snapshot
    self.close = close
    _chosen = State(initialValue: Set(snapshot.map(\.id)))
  }
  static func size(_ n: Int) -> NSSize { NSSize(width: 316, height: 108 + CGFloat(min(6, n)) * 48) }
  var body: some View {
    let live = m.reviewable(snapshot)
    let selection = chosen.intersection(live)
    VStack(spacing: 0) {
      HStack {
        Text("加入运行中的会话").font(.headline)
        Spacer()
        Button(selection == live ? "取消全选" : "全选") {
          chosen = selection == live ? [] : live
        }.buttonStyle(.plain).foregroundStyle(Color(nsColor: .systemBlue)).disabled(live.isEmpty)
      }.padding(.horizontal, 16).frame(height: 50)
      Divider()
      ScrollView {
        VStack(spacing: 0) {
          ForEach(snapshot) { entry in
            let enabled = live.contains(entry.id)
            Button {
              if chosen.contains(entry.id) {
                chosen.remove(entry.id)
              } else {
                chosen.insert(entry.id)
              }
            } label: {
              HStack(spacing: 10) {
                let checked = selection.contains(entry.id)
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                  .font(.system(size: 16)).foregroundStyle(
                    checked ? Color(nsColor: .systemBlue) : Color(nsColor: .secondaryLabelColor))
                VStack(alignment: .leading, spacing: 3) {
                  Text(entry.chat.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                  Text(entry.chat.project).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if !enabled {
                  Text(m.runsReady ? "已不在列表" : "刷新中").font(.caption).foregroundStyle(.secondary)
                } else if m.runs.first(where: { $0.id == entry.id })?.waiting == true {
                  Text("等你回答").font(.caption).foregroundStyle(Color(nsColor: .systemBlue))
                } else {
                  StatusMark(running: true)
                }
              }.padding(.horizontal, 16).frame(height: 48).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!enabled).help(entry.chat.title)
          }
        }
      }
      Divider()
      HStack {
        Text("已选 \(selection.count) 条").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button(action: close) {
          Text("取消").frame(width: 58, height: 28).background(.primary.opacity(0.08), in: Capsule())
        }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
        Button {
          close()
          m.addReviewed(snapshot, selection: selection)
        } label: {
          Text("加入").fontWeight(.medium).foregroundStyle(Color.white).frame(width: 64, height: 28)
            .background(Color(nsColor: .systemBlue), in: Capsule())
        }.buttonStyle(.plain).keyboardShortcut(.defaultAction).disabled(selection.isEmpty)
      }.padding(.horizontal, 16).frame(height: 56)
    }.frame(width: Self.size(snapshot.count).width, height: Self.size(snapshot.count).height)
      .foregroundStyle(Color(nsColor: .labelColor), Color(nsColor: .secondaryLabelColor))
      .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
  }
}

extension Delegate {
  func showRunning() {
    let snapshot = m.availableRuns
    guard reviewPanel == nil, editor == nil, m.runsReady, !snapshot.isEmpty else { return }
    dismissPreview()
    let panel = EditingPanel(
      contentRect: NSRect(origin: .zero, size: RunningReview.size(snapshot.count)),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.becomesKeyOnlyIfNeeded = false
    panel.hidesOnDeactivate = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.level = .floating
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    panel.contentView = Host(
      rootView: RunningReview(m: m, snapshot: snapshot) { [weak self] in self?.closeRunning() })
    panel.delegate = self
    reviewPanel = panel
    placeNote(panel, at: min(bar.frame.maxY - 20, bar.frame.minY + panel.frame.height - 24))
    panel.makeKeyAndOrderFront(nil)
  }
  func closeRunning() {
    let old = reviewPanel
    reviewPanel = nil
    old?.orderOut(nil)
  }
  func windowDidResignKey(_ note: Notification) {
    if let panel = reviewPanel, note.object as? NSWindow === panel { closeRunning() }
  }
}
