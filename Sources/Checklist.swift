import SwiftUI

struct Todo: Identifiable, Equatable, Codable {
  var id = UUID()
  var text: String
  var done = false
  static func clean(_ items: [Todo]) -> [Todo] {
    items.compactMap { item in
      var row = item
      row.text = row.text.trimmingCharacters(in: .whitespacesAndNewlines)
      return row.text.isEmpty ? nil : row
    }
  }
}
extension Model {
  func hasNote(_ id: String) -> Bool { notes[id] != nil || lists[id]?.isEmpty == false }
  func remaining(_ id: String) -> Int { lists[id]?.filter { !$0.done }.count ?? 0 }
  func saveList(_ id: String, _ rows: [Todo]) {
    let items = Todo.clean(rows)
    let key = "checklist." + id
    if items.isEmpty {
      lists[id] = nil
      preferences.removeObject(forKey: key)
    } else if let data = try? JSONEncoder().encode(items) {
      lists[id] = items
      preferences.set(data, forKey: key)
    }
  }
  func loadList(_ id: String) {
    guard let data = preferences.data(forKey: "checklist." + id) else {
      lists[id] = nil
      return
    }
    lists[id] = try? JSONDecoder().decode([Todo].self, from: data)
  }
}
struct TodoBadge: View {
  let count: Int
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Text(count > 99 ? "99+" : String(count))
        .font(.system(size: 10, weight: .bold, design: .rounded)).monospacedDigit()
        .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
        .foregroundStyle(.white).background(Color(nsColor: .systemBlue), in: Capsule())
        .padding(3).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel("还有 \(count) 项待办，打开清单")
  }
}
struct TodoList: View {
  @Binding var rows: [Todo]
  @FocusState private var current: UUID?
  func add(_ proxy: ScrollViewProxy) {
    if rows.last?.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != true {
      rows.append(Todo(text: ""))
    }
    guard let id = rows.last?.id else { return }
    DispatchQueue.main.async {
      proxy.scrollTo(id, anchor: .bottom)
      current = id
    }
  }
  var body: some View {
    ScrollViewReader { proxy in
      VStack(spacing: 6) {
        HStack {
          Label("待办清单", systemImage: "checklist").font(.headline)
          let remaining = Todo.clean(rows).filter { !$0.done }.count
          if remaining > 0 { Text("\(remaining) 项未完成").font(.caption).foregroundStyle(.secondary) }
          Spacer()
          Button {
            add(proxy)
          } label: {
            Label("添加", systemImage: "plus")
          }.buttonStyle(.borderless)
        }
        ScrollView {
          VStack(spacing: 2) {
            ForEach($rows) { $row in
              HStack(alignment: .firstTextBaseline, spacing: 8) {
                Button {
                  row.done.toggle()
                } label: {
                  Image(systemName: row.done ? "checkmark.circle.fill" : "circle").font(
                    .system(size: 16)
                  )
                  .foregroundStyle(row.done ? Color.blue : Color.secondary)
                }.buttonStyle(.plain).accessibilityLabel(row.done ? "恢复待办" : "标为完成")
                TextField("输入待办，回车添加下一项", text: $row.text)
                  .textFieldStyle(.plain).focused($current, equals: row.id)
                  .foregroundStyle(row.done ? Color.secondary : Color.primary)
                  .strikethrough(row.done)
                  .onSubmit { add(proxy) }
                let key = row.id
                Button {
                  rows.removeAll { $0.id == key }
                } label: {
                  Image(systemName: "xmark").font(.system(size: 10)).frame(width: 18, height: 18)
                }.buttonStyle(.plain).foregroundStyle(.secondary).help("移除这项")
              }.padding(.horizontal, 8).frame(minHeight: 29).id(row.id)
            }
            if rows.isEmpty {
              Button("＋  添加第一项待办") { add(proxy) }.buttonStyle(.plain)
                .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 12)
            }
          }.padding(.vertical, 4)
        }.background(.background, in: RoundedRectangle(cornerRadius: 10))
      }
    }
  }
}
