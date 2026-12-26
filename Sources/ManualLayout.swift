import SwiftUI

enum RailLayout: String, CaseIterable {
  case full, compact, mini
  var width: CGFloat {
    switch self {
    case .full: return 285
    case .compact: return 185
    case .mini: return 48
    }
  }
  var name: String {
    switch self {
    case .full: return "完整 · 285"
    case .compact: return "精简 · 185"
    case .mini: return "极简 · 48"
    }
  }
}
extension Model {
  var layout: RailLayout { pinned.isEmpty || collapsed ? .full : lockedLayout ?? .full }
  var locked: Bool { lockedLayout != nil }
  var barHeight: CGFloat {
    if collapsed { return headerHeight }
    let rows = min(pinned.count, 8)
    if layout == .full {
      return headerHeight + 11 + ManageRail.height + quotaHeight
        + CGFloat(pinned.isEmpty ? 100 : rows * 58)
    }
    return headerHeight + 9 + (layout == .mini ? 0 : ManageRail.height)
      + CGFloat(rows * (layout == .mini ? 40 : 44))
  }
  func restoreLayout() {
    lockedLayout = preferences.string(forKey: "lockedLayout").flatMap(RailLayout.init(rawValue:))
    collapsed = lockedLayout != nil && preferences.bool(forKey: "lockedFolded")
  }
  func setLayout(_ value: RailLayout?, folded: Bool = false) {
    lockedLayout = value
    collapsed = value == .full && folded
    preferences.set(value?.rawValue, forKey: "lockedLayout")
    preferences.set(collapsed, forKey: "lockedFolded")
    if let value, value != .full { preferences.set(value.rawValue, forKey: "lastNarrowWidth") }
    onSize()
  }
  func toggleLock() {
    setLayout(locked ? nil : layout, folded: collapsed)
  }
  func toggleWidth() {
    guard locked, !pinned.isEmpty else { return }
    let narrow: RailLayout =
      preferences.string(forKey: "lastNarrowWidth") == "compact" ? .compact : .mini
    setLayout(layout == .full ? narrow : .full)
  }
}
struct WidthToggle: View {
  @ObservedObject var m: Model
  var body: some View {
    let full = m.layout == .full
    let label = full ? "收回窄栏，保持锁定" : "展开专注栏，保持锁定"
    SmallButton(icon: full ? "chevron.left" : "chevron.right", tip: label, action: m.toggleWidth)
      .accessibilityLabel(label)
  }
}
struct RailPin: View {
  @ObservedObject var m: Model
  var body: some View {
    let tip = m.locked ? "解锁，恢复完整栏" : "锁定当前样式"
    SmallButton(icon: m.locked ? "pin.fill" : "pin", tip: tip, action: m.toggleLock)
      .foregroundStyle(m.locked ? Color(nsColor: .systemBlue) : Color.primary)
      .accessibilityLabel(tip)
  }
}
struct SlimBar: View {
  @ObservedObject var m: Model
  var mini: Bool { m.layout == .mini }
  @State private var hovered: String?
  var body: some View {
    VStack(spacing: 0) {
      RailGrip(mini: mini, fold: m.fold)
      if mini {
        VStack(spacing: 0) {
          RailPin(m: m)
          if m.locked { WidthToggle(m: m) }
        }.frame(height: m.headerHeight - RailGrip.height)
      } else {
        RailTools(m: m)
      }
      Divider().padding(.horizontal, 8)
      ScrollView {
        VStack(spacing: 0) {
          ForEach(Array(m.pinned.enumerated()), id: \.element) { i, id in
            Button {
              if let chat = m.chat(id) { m.jump(chat) }
            } label: {
              HStack(spacing: 6) {
                ZStack {
                  if m.asking.contains(id) {
                    Image(systemName: "questionmark.circle.fill").foregroundStyle(
                      Color(nsColor: .systemBlue))
                  } else if m.states[id] == .working {
                    StatusMark(running: true)
                  } else if m.focus.ids.contains(id) {
                    Circle().fill(Color(nsColor: .systemBlue)).frame(width: 9, height: 9)
                  } else {
                    Text(String(i + 1)).font(.system(size: 12, weight: .medium, design: .rounded))
                      .foregroundStyle(.secondary)
                  }
                }.frame(width: 18, height: 18)
                if !mini {
                  Text(m.chat(id)?.title ?? "会话不可用").lineLimit(1).font(
                    .system(size: 12.5, weight: .medium))
                  Spacer(minLength: 0)
                  if hovered == id {
                    Color.clear.frame(width: 22, height: 18)
                  } else if m.focus.marked(id) {
                    Image(systemName: "bookmark.fill").foregroundStyle(Color(nsColor: .systemBlue))
                      .font(.caption)
                  }
                }
              }.frame(maxWidth: .infinity).frame(height: mini ? 40 : 44)
                .background(
                  .primary.opacity(m.focus.current == id ? 0.13 : 0),
                  in: RoundedRectangle(cornerRadius: 10)
                )
                .overlay(alignment: .topTrailing) {
                  if mini && m.focus.marked(id) {
                    Image(systemName: "bookmark.fill").foregroundStyle(Color(nsColor: .systemBlue))
                      .font(.system(size: 9))
                  }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(m.chat(id)?.title ?? "会话").help(
              m.chat(id)?.title ?? "会话"
            )
            .overlay(alignment: .trailing) {
              if !mini && hovered == id { RemoveButton(m: m, id: id) }
            }
            .onHover { inside in
              if inside { hovered = id } else if hovered == id { hovered = nil }
            }
            .contextMenu {
              Button(m.focus.marked(id) ? "取消续看" : "保留为续看") {
                if m.focus.marked(id) { m.focus.unmark(id) } else { m.focus.mark(id) }
              }
              Button("标注与待办…") { m.annotate(id) }
              if !mini { Button("从专注栏移出") { m.removeChat(id) } }
            }
          }
        }.padding(.horizontal, mini ? 5 : 9).padding(.vertical, 4)
      }.scrollIndicators(.never)
      if !mini { ManageRail(m: m) }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .foregroundStyle(Color(nsColor: .labelColor), Color(nsColor: .secondaryLabelColor))
      .glassEffect(.clear, in: RoundedRectangle(cornerRadius: mini ? 21 : 23, style: .continuous))
  }
}
