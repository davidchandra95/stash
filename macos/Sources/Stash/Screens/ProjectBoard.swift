import StashModel
import SwiftUI

/// Column bounds are in window coordinates. Card measurements stay local to a
/// column, so scrolling only needs to update the three column origins.
struct BoardLayout {
  struct Drop: Equatable {
    let column: TaskStage
    let index: Int
    let y: CGFloat
  }

  var viewport = CGRect.null
  var columns: [TaskStage: CGRect] = [:]
  var headers: [TaskStage: CGFloat] = [:]
  var order: [TaskStage: [String]] = [:]
  var cards: [TaskStage: [String: CGRect]] = [:]

  func card(at point: CGPoint) -> (id: String, frame: CGRect)? {
    guard viewport.contains(point), let (column, bounds) = columns.first(where: { $0.value.contains(point) }) else { return nil }
    let local = CGPoint(x: point.x - bounds.minX, y: point.y - bounds.minY)
    guard let card = cards[column]?.first(where: { $0.value.contains(local) }) else { return nil }
    return (card.key, card.value.offsetBy(dx: bounds.minX, dy: bounds.minY))
  }

  /// Count offscreen cards in the index. Only measured cards can be a drop edge.
  func drop(at point: CGPoint, excluding id: String) -> Drop? {
    guard viewport.contains(point), let (column, bounds) = columns.first(where: { $0.value.contains(point) }) else { return nil }
    let ids = order[column] ?? []
    let y = point.y - bounds.minY
    var index = 0, best: Drop?
    func consider(_ edge: CGFloat) {
      if let best, abs(best.y - y) <= abs(edge - y) { return }
      best = Drop(column: column, index: index, y: edge)
    }
    if ids.isEmpty, let header = headers[column] { consider(header + 4) }
    for other in ids {
      let rect = cards[column]?[other]
      if let rect { consider(rect.minY - 4) }
      if other != id { index += 1 }
      if let rect { consider(rect.maxY + 4) }
    }
    guard let best, ids.firstIndex(of: id) != best.index else { return nil }
    return best
  }
}

struct ProjectBoard: View {
  let app: AppModel
  let tasks: [TaskItem]
  let drag: TaskDrag
  @GestureState private var isDragging = false
  @State private var started = false

  var body: some View {
    let selected = app.selectedTaskID.flatMap { id in tasks.first { $0.id == id }?.stage.column }
    ScrollViewReader { scroller in
      StashScrollView(.horizontal) {
        HStack(alignment: .top, spacing: 16) {
          ForEach(TaskStage.columns) { stage in
            column(stage, cards: tasks.filter { $0.stage.column == stage }).id(stage)
          }
        }
        .containerRelativeFrame(.horizontal) { width, _ in max(666, width) }
        .background(TaskListAnchor(drag: drag, board: true))
        .simultaneousGesture(cardDrag)
      }
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bounds in
        let resized = drag.board.viewport.width != bounds.width
        drag.board.viewport = bounds
        if resized, let selected { scroller.scrollTo(selected) }
      }
      .onChange(of: selected) {
        if let selected { scroller.scrollTo(selected) }
      }
    }
    .onChange(of: tasks, initial: true) { drag.showBoard(tasks) }
    .onChange(of: isDragging) {
      if !isDragging && started { drag.cancel(); started = false }
    }
    .onDisappear {
      drag.cancel()
      drag.clearPreview()
      drag.board = BoardLayout()
    }
  }

  /// Keep the gesture on the board so the source can scroll offscreen. Escape
  /// clears the held card and subsequent mouse motion cannot start another drag.
  private var cardDrag: some Gesture {
    DragGesture(minimumDistance: 6, coordinateSpace: .global)
      .updating($isDragging) { _, dragging, _ in dragging = true }
      .onChanged { value in
        if !started {
          started = true
          guard let card = drag.board.card(at: value.startLocation), let task = app.library.task(card.id) else { return }
          drag.hold(task, at: value.startLocation, card: card.frame)
        }
        drag.move(to: value.location)
      }
      .onEnded { value in
        drag.move(to: value.location)
        drag.finishCard(in: app)
        started = false
      }
  }

  private func column(_ stage: TaskStage, cards: [TaskItem]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text(stage.label).font(.system(size: 15, weight: .bold))
        if app.preferences.showsCounts {
          Text("\(cards.count)").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.secondaryInk).monospacedDigit()
        }
      }
      .padding(.horizontal, 4).padding(.bottom, 4)
      .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(stage)).maxY } action: { drag.board.headers[stage] = $0 }
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isHeader)
      LazyVStack(spacing: 8) {
        ForEach(Array(cards.enumerated()), id: \.element.id) { index, task in
          let moving = drag.task?.id == task.id
          BoardCard(app: app, task: task, index: index, count: cards.count)
            .opacity(moving ? 0 : 1)
            .background(moving ? Color.strongFill : .clear, in: .rect(cornerRadius: 12))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(stage)) } action: {
              drag.board.cards[stage, default: [:]][task.id] = $0
            }
            .onDisappear { drag.board.cards[stage]?[task.id] = nil }
        }
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity, minHeight: 180, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.fill, in: .rect(cornerRadius: 16))
    .overlay(alignment: .topLeading) {
      if let drop = drag.boardDrop, drop.column == stage {
        TaskInsertionLine()
          .padding(.leading, 6).padding(.trailing, 14)
          .offset(y: drop.y - 4)
      }
    }
    .coordinateSpace(.named(stage))
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { drag.board.columns[stage] = $0 }
  }
}

private struct BoardCard: View {
  let app: AppModel
  let task: TaskItem
  let index: Int
  let count: Int
  @FocusState private var focused: Bool

  private func move(_ step: Int) {
    guard (0..<count).contains(index + step) else { return }
    app.placeCard(task, in: task.stage.column, at: index + step)
  }

  var body: some View {
    HStack(alignment: .top, spacing: 2) {
      Button { app.toggle(task) } label: { Checkbox(isDone: task.isDone, isCancelled: task.isCancelled, priority: task.priority) }
        .buttonStyle(.plain).focusable(false).padding(.vertical, -9).padding(.leading, -8)
        .accessibilityLabel(task.isDone ? "Mark “\(task.title)” not done" : "Mark “\(task.title)” done")
      VStack(alignment: .leading, spacing: 7) {
        Text(task.title).font(.system(size: 14, weight: .medium)).strikethrough(!task.isOpen).lineLimit(3)
          .foregroundStyle(task.isOpen ? Color.ink : .secondaryInk)
        if task.isCancelled {
          Text(task.stage.label).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk)
        } else if task.due != nil || (task.priority == .high && task.isOpen) {
          HStack(spacing: 7) {
            if task.priority == .high, task.isOpen {
              Icon("flag.fill", size: 14).foregroundStyle(task.priority.color).accessibilityLabel("High priority")
            }
            if task.due != nil {
              Text(app.calendar.clock.schedule(of: task).label(app.calendar.today) ?? "").font(.system(size: 13)).monospacedDigit()
                .foregroundStyle(task.isOpen && (app.calendar.clock.due(of: task) ?? app.calendar.today) < app.calendar.today ? Color.late : .secondaryInk)
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(12)
    .background(Color.card, in: .rect(cornerRadius: 12))
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(app.selectedTaskID == task.id ? Color.ink : .clear, lineWidth: 2))
    .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
    .contentShape(.rect(cornerRadius: 12))
    .onTapGesture { focused = true; app.selectTask(task.id) }
    .focusable()
    .focused($focused)
    .onKeyPress(keys: [.upArrow, .downArrow]) { key in
      guard key.modifiers.contains(.option) else { return .ignored }
      move(key.key == .upArrow ? -1 : 1)
      return .handled
    }
    .onKeyPress(.return) { app.selectTask(task.id); return .handled }
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { app.selectTask(task.id) }
    .accessibilityAction(named: "Move Up") { move(-1) }
    .accessibilityAction(named: "Move Down") { move(1) }
    .contextMenu {
      TaskItems(app: app, task: task)
      Divider()
      Button("Move Up") { move(-1) }.disabled(index == 0)
      Button("Move Down") { move(1) }.disabled(index + 1 == count)
    }
  }
}
