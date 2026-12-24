import StashEditor
import StashModel
import SwiftUI

enum ProjectLayout: String, CaseIterable, Identifiable {
  case cards, table, timeline
  var id: Self { self }
}

private struct ProjectSelection: Equatable {
  let layout: ProjectLayout
  let all: Bool
}

struct ProjectsScreen: View {
  let app: AppModel
  @State private var width: CGFloat = 1000

  var body: some View {
    @Bindable var app = app
    let all = app.library.summaries(today: app.today)
    let shown = all.filter { app.showsAllProjects || $0.project.status == .active || $0.project.status == .planned }
    let rows = app.projectSort.sorted(shown, descending: app.isProjectSortDescending)
    StashScrollView {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: Spacing.pageActions) {
          PageTitle("Projects")
          Spacer()
          Tabs("Layout", selection: $app.projectLayout, ProjectLayout.allCases.map { .init(value: $0, title: $0.rawValue.capitalized) })
          Button { app.newProject(from: .page) } label: { Label("New project", icon: "plus") }.buttonStyle(BlockButtonStyle()).focusable(false)
            .creationAnchor(.page)
        }
        if all.isEmpty {
          EmptyMessage(title: "No projects yet", message: "Start one to gather tasks, dates and a notebook.", action: ("New project", { app.newProject(from: .empty) }))
        } else {
          ViewThatFits(in: .horizontal) {
            HStack { stats(all); Spacer(); scope }
            VStack(alignment: .leading, spacing: 16) { stats(all); scope }
          }
          .padding(.top, 12).padding(.bottom, 24)
          VStack(alignment: .leading, spacing: 0) {
            if rows.isEmpty {
              EmptyMessage(title: "No active or planned projects", message: "Completed or paused projects are hidden.",
                           action: ("Show all projects", { app.showsAllProjects = true }))
            } else {
              layouts(rows)
            }
          }
          .tabReveal(on: ProjectSelection(layout: app.projectLayout, all: app.showsAllProjects))
        }
      }
      .pageFrame(app.projectLayout == .cards ? .library : .wide)
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
      .frame(maxWidth: .infinity)
    }
  }
  private var scope: some View {
    @Bindable var app = app
    return Tabs("Projects shown", selection: $app.showsAllProjects, [false: "Active & planned", true: "All"]).fixedSize()
  }
  @ViewBuilder private func layouts(_ rows: [ProjectSummary]) -> some View {
    switch app.projectLayout {
    case .cards:
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 420), spacing: 22, alignment: .top)], spacing: 28) {
        ForEach(rows) { ProjectCard(app: app, summary: $0) }
      }
    case .table: ProjectTable(app: app, rows: rows, isWide: width >= 952)
    case .timeline: ProjectTimelineView(app: app, projects: rows.map(\.project), width: width - 2 * Spacing.pageInset)
    }
  }
  private func stats(_ rows: [ProjectSummary]) -> some View {
    let done = rows.reduce(0) { $0 + $1.done }, total = rows.reduce(0) { $0 + $1.total }
    let attention = rows.count { $0.health == .overdue || $0.health == .atRisk }
    return HStack(spacing: 44) {
      stat("\(rows.count { $0.project.status == .active })", "active")
      stat("\(total - done)", "open tasks")
      stat("\(total == 0 ? 0 : Int((Double(done) / Double(total) * 100).rounded()))%", "completed")
      stat("\(attention)", attention == 1 ? "needs attention" : "need attention")
    }
  }
  private func stat(_ value: String, _ label: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(value).font(.interface(size: 34, weight: .heavy)).tracking(-0.8).monospacedDigit()
      Text(label).font(.interface(size: 14)).foregroundStyle(Color.secondaryInk)
    }
    .accessibilityElement(children: .combine)
  }
}

extension Project {
  /// "17 Dec to 1 Jan".
  func dates(today: Day) -> String? {
    func text(_ day: Day) -> String { Day.format(day, day.year == today.year ? "d MMM" : "d MMM yyyy") }
    if let start, let end { return "\(text(start)) to \(text(end))" }
    return start.map { "From \(text($0))" } ?? end.map { "Until \(text($0))" }
  }
}

struct ProjectItems: View {
  let app: AppModel
  let project: Project
  var body: some View {
    Button("Edit…") { app.editProject(project.id) }
    Menu("Status") { ProjectStatusItems(app: app, project: project) }
    Divider()
    Button("Delete…", role: .destructive) { app.askToDeleteProject(project.id) }
  }
}
struct ProjectStatusItems: View {
  let app: AppModel
  let project: Project
  var body: some View {
    ForEach(ProjectStatus.allCases) { status in
      Button(status.label) { app.library.updateProject(project.id) { $0.status = status } }
    }
  }
}

struct ProgressBar: View {
  let ratio: Double?
  let tint: Tint
  var body: some View {
    Capsule().fill(Color.strongFill)
      .overlay(alignment: .leading) {
        GeometryReader { Capsule().fill(tint.waves[0]).frame(width: $0.size.width * (ratio ?? 0)) }
      }
      .clipShape(.capsule)
      .frame(height: 8)
      .accessibilityElement()
      .accessibilityLabel("\(Int(((ratio ?? 0) * 100).rounded()))% done")
  }
}

private struct ProjectCard: View {
  let app: AppModel
  let summary: ProjectSummary
  var body: some View {
    let project = summary.project
    Button { app.openProject(project.id) } label: {
      VStack(alignment: .leading, spacing: 0) {
        ZStack(alignment: .topLeading) {
          Cover(tint: project.tint, seed: project.id)
          Text(project.name).font(InterfaceType.cardTitle).tracking(-0.4).lineLimit(2).multilineTextAlignment(.leading)
            .foregroundStyle(project.tint.coverInk).padding(.horizontal, 18).padding(.vertical, 16)
          if let notebook = app.library.notebook(project.notebookID) {
            Badge(title: notebook.name, tint: project.tint, isOnCover: true).padding(14)
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
          }
        }
        .frame(height: 148)
        .clipShape(.rect(cornerRadius: 16))
        if !project.details.isEmpty {
          Text(project.details).font(.interface(size: 14)).foregroundStyle(Color.secondaryInk)
            .multilineTextAlignment(.leading).lineLimit(2).padding(.top, 10)
        }
        ProgressBar(ratio: summary.ratio, tint: project.tint).padding(.top, 12)
        HStack(spacing: 8) {
          Text(summary.total == 0 ? "No tasks yet" : "\(summary.done) of \(summary.total) done")
          Spacer(minLength: 0)
          if let health = summary.health, health != .onTrack {
            Badge(title: health.label, tint: health.tint)
          } else if project.status == .active {
            if let end = project.end { Text("Ends \(Day.format(end, end.year == app.today.year ? "d MMM" : "d MMM yyyy"))") }
          } else {
            Badge(title: project.status.label, tint: project.status.tint)
          }
        }
        .font(InterfaceType.projectProgress).foregroundStyle(Color.secondaryInk).monospacedDigit().lineLimit(1)
        .frame(height: 25)
        .padding(.top, 7)
        if summary.overdue > 0 {
          Text("\(summary.overdue) overdue").font(InterfaceType.overdue).foregroundStyle(Color.late)
        }
      }
      .contentShape(.rect)
    }
    .buttonStyle(.stashPlain)
    .creationAnchor(.editProject(project.id))
    .contextMenu { ProjectItems(app: app, project: project) }
  }
}

private struct ProjectTable: View {
  let app: AppModel
  let rows: [ProjectSummary]
  let isWide: Bool

  var body: some View {
    LazyVStack(spacing: 0) {
      line {
        heading(.name, "Name").padding(.leading, 46)
      } dates: {
        heading(.end, "Dates")
      } progress: {
        heading(.progress, "Progress")
      } open: {
        heading(.open, "Open")
      } state: {
        heading(.health, "Health")
        heading(.status, "Status")
      }
      .frame(height: 34)
      Divider().overlay(Color.line)
      ForEach(rows) { row in
        let project = row.project
        Button { app.openProject(project.id) } label: {
          line {
            Thumbnail(tint: project.tint, seed: project.id, size: 34)
            Text(project.name).font(InterfaceType.projectName)
          } dates: {
            Text(project.dates(today: app.today) ?? "No dates").foregroundStyle(Color.secondaryInk)
          } progress: {
            if isWide { ProgressBar(ratio: row.ratio, tint: project.tint).frame(width: 84) }
            Text("\(row.done)/\(row.total)").foregroundStyle(Color.secondaryInk)
          } open: {
            Text("\(row.open)")
            if row.overdue > 0 { Text("\(row.overdue) late").foregroundStyle(Color.late).font(InterfaceType.overdue) }
          } state: {
            if let health = row.health { Badge(title: health.label, tint: health.tint) }
            Badge(title: project.status.label, tint: project.status.tint)
          }
          .frame(height: 58)
        }
        .buttonStyle(RowButtonStyle())
        .creationAnchor(.editProject(project.id))
        .contextMenu { ProjectItems(app: app, project: project) }
        Divider().overlay(Color.line)
      }
    }
    .font(InterfaceType.projectProgress)
    .monospacedDigit()
    .lineLimit(1)
  }
  private func line(
    @ViewBuilder name: () -> some View, @ViewBuilder dates: () -> some View, @ViewBuilder progress: () -> some View,
    @ViewBuilder open: () -> some View, @ViewBuilder state: () -> some View
  ) -> some View {
    HStack(spacing: 12) {
      HStack(spacing: 12) { name() }.frame(maxWidth: .infinity, alignment: .leading)
      if isWide { HStack { dates() }.frame(width: 170, alignment: .leading) }
      HStack(spacing: 8) { progress() }.frame(width: isWide ? 144 : 84, alignment: .leading)
      HStack(spacing: 6) { open() }.frame(width: 88, alignment: .leading)
      HStack(spacing: 8) { state() }.frame(width: 190, alignment: .trailing)
    }
    .padding(.horizontal, 8)
  }
  private func heading(_ sort: ProjectSort, _ title: String) -> some View {
    let isOn = app.projectSort == sort
    return Button {
      app.isProjectSortDescending = isOn && !app.isProjectSortDescending
      app.projectSort = sort
    } label: {
      HStack(spacing: 4) {
        Text(title)
        if isOn { Icon(app.isProjectSortDescending ? "chevron-down" : "chevron-up", size: 13) }
      }
      .font(.interface(size: 13, weight: .semibold))
      .foregroundStyle(isOn ? Color.ink : .secondaryInk)
      .frame(maxHeight: .infinity)
      .contentShape(.rect)
    }
    .buttonStyle(.stashPlain)
    .focusable(false)
    .accessibilityLabel("Sort by \(title.lowercased())")
    .accessibilityValue(isOn ? (app.isProjectSortDescending ? "Descending" : "Ascending") : "")
  }
}

private struct ProjectTimelineView: View {
  let app: AppModel
  let projects: [Project]
  let width: CGFloat
  @State private var position = ScrollPosition()

  var body: some View {
    let dated = projects.filter { $0.start != nil || $0.end != nil }
    let undated = projects.filter { $0.start == nil && $0.end == nil }
    if let range = ProjectTimeline(projects, today: app.today) {
      let step = max(7, width / CGFloat(range.days))
      let x = { (day: Day) in CGFloat(range.start.days(until: day)) * step }
      StashScrollView(.horizontal) {
        ZStack(alignment: .topLeading) {
          ForEach(range.months, id: \.self) { month in
            HStack(spacing: 0) {
              Rectangle().fill(Color.line).frame(width: 1)
              Text(Day.format(month, month.month == 1 ? "MMM yyyy" : "MMM"))
                .font(.interface(size: 14, weight: .medium)).foregroundStyle(Color.secondaryInk).padding(.leading, 8)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .fixedSize(horizontal: true, vertical: false)
            .offset(x: x(month))
          }
          Rectangle().fill(Color.accent).frame(width: 2).padding(.top, 26).offset(x: x(app.today) + step / 2)
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 10) {
            ForEach(dated) { project in
              // Without an end it runs on, without a start it only marks its end.
              let from = project.start ?? project.end!, to = project.end ?? range.end
              bar(project, max(12, CGFloat(from.days(until: to) + 1) * step)).offset(x: x(from))
            }
          }
          .padding(.top, 34)
          .padding(.bottom, 10)
        }
        .frame(width: CGFloat(range.days) * step, alignment: .topLeading)
      }
      .scrollPosition($position)
      .onAppear { position.scrollTo(x: max(0, x(app.today) - width / 3)) }
    }
    if !undated.isEmpty {
      SectionHeading(title: "Without dates", count: undated.count).padding(.top, 26).padding(.bottom, 10)
      ForEach(undated) { project in
        Button { app.openProject(project.id) } label: {
          HStack(spacing: 12) {
            Thumbnail(tint: project.tint, seed: project.id, size: 30)
            Text(project.name).font(InterfaceType.projectName)
            Spacer()
          }
          .frame(height: 46).padding(.horizontal, 8)
        }
        .buttonStyle(RowButtonStyle())
      }
    }
  }
  /// A short bar has its name next to it.
  private func bar(_ project: Project, _ width: CGFloat) -> some View {
    let isShort = width < CGFloat(project.name.count) * 8.5 + 28
    return Button { app.openProject(project.id) } label: {
      HStack(spacing: 8) {
        RoundedRectangle(cornerRadius: 12).fill(project.tint.blockFill).frame(width: width)
          .mask {
            LinearGradient(
              stops: [.init(color: .black, location: 0.3), .init(color: .black.opacity(project.end == nil ? 0.1 : 1), location: 1)],
              startPoint: .leading, endPoint: .trailing)
          }
          .overlay(alignment: .leading) {
            if !isShort { Text(project.name).foregroundStyle(project.tint.blockInk).padding(.horizontal, 14) }
          }
        if isShort { Text(project.name).fixedSize() }
      }
      .font(.interface(size: 14, weight: .semibold)).lineLimit(1)
      .frame(height: 46)
      .contentShape(.rect)
    }
    .buttonStyle(.stashPlain)
    .help(project.dates(today: app.today) ?? "")
    .creationAnchor(.editProject(project.id))
    .contextMenu { ProjectItems(app: app, project: project) }
  }
}
