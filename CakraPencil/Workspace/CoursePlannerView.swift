import CakraCore
import PDFKit
import SwiftUI

/// Course Planner page (like Purple Pen): map with the course overprint, a dedicated tool rail
/// (navigate, start, control, finish), and the full Course panel: Courses · Controls · Descriptions · Report.
/// Uses the same workspace model, so undo, autosave, and map data stay shared.
struct CoursePlannerView: View {
    @ObservedObject var model: WorkspaceModel
    @State private var showingExport = false
    /// Mac: bottom edge of the toolbar strip; the map canvas starts below it (frame not covered).
    @State private var bandBottom: CGFloat = 0
    @State private var showingPreview = false
    @State private var importingImage = false
    @State private var tab = CoursePlannerView.initialTab
    /// iPad: the right panel can be hidden with its edge handle.
    @State private var panelOpen = true

    /// DEBUG `-cp-course-no-panel`: no panel, to isolate the panel's render cost in performance tests.
    private static var hidePanelForProbe: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-cp-course-no-panel")
        #else
        false
        #endif
    }

    private static var initialTab: CourseTab {
        #if DEBUG
        // For performance tests/screenshots: `-cp-course-tab Report`.
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-cp-course-tab"), i + 1 < args.count, let t = CourseTab(rawValue: args[i + 1]) { return t }
        #endif
        return .courses
    }

    var body: some View {
        ZStack {
            MapCanvas(model: model, role: .course)
                .padding(.top, bandBottom)
                .ignoresSafeArea(edges: bandBottom > 0 ? [.bottom, .horizontal] : .all)

            VStack(spacing: 0) {
                CourseTopBar(model: model, showingExport: $showingExport, showingPreview: $showingPreview)
                // Tools + map controls + status sit in the top toolbar band (Mac and iPad); right panel below it.
                VStack(alignment: .leading, spacing: 0) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: CP.Space.s) {
                            CourseToolRail(model: model, importingImage: $importingImage, horizontal: true)
                            BandSeparator()
                            MapControls(model: model, horizontal: true, showsCompass: false)
                            Spacer(minLength: 0)
                            DigitalCompass(model: model, live: model.live, embedded: true).modifier(BandCornerPadding())
                        }
                        // iPad portrait: course tools on the first row, map controls on the second.
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: CP.Space.s) {
                                CourseToolRail(model: model, importingImage: $importingImage, horizontal: true)
                                Spacer(minLength: 0)
                                DigitalCompass(model: model, live: model.live, embedded: true).modifier(BandCornerPadding())
                            }
                            Rectangle().fill(CP.line).frame(height: 1)
                            HStack {
                                MapControls(model: model, horizontal: true, showsCompass: false)
                                Spacer(minLength: 0)
                            }
                        }
                        // Fallback: the row scrolls sideways.
                        HStack(spacing: 0) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: CP.Space.s) {
                                    CourseToolRail(model: model, importingImage: $importingImage, horizontal: true)
                                    BandSeparator()
                                    MapControls(model: model, horizontal: true, showsCompass: false)
                                }
                            }
                            DigitalCompass(model: model, live: model.live, embedded: true).modifier(BandCornerPadding())
                        }
                    }
                    .padding(.horizontal, CP.Space.s)
                    .padding(.vertical, 2)
                    CourseStatusBar(model: model)
                }
                .modifier(MacBand())
                .modifier(BandBottomReader(space: "course"))
                // Right panel spans the full right side, from below the strip to the bottom of the window.
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    // iPad: tap or swipe the handle to hide / show the panel.
                    if !CP.isMac && !Self.hidePanelForProbe { PanelEdgeHandle(isOpen: $panelOpen) }
                    if !Self.hidePanelForProbe && (CP.isMac || panelOpen) {
                        CoursePlannerPanel(model: model, tab: $tab, showingExport: $showingExport, showingPreview: $showingPreview,
                                           importingImage: $importingImage)
                            .frame(width: CP.isMac ? 400 : 340)
                            .clipped()
                            .transition(.move(edge: .trailing))
                    }
                }
                .frame(maxHeight: .infinity)
            }

            if let notice = model.notice {
                VStack {
                    // The tool band is at the top, so messages appear at the bottom.
                    Spacer()
                    Toast(text: notice) { model.notice = nil }
                        .padding(.bottom, CP.Space.xl)
                }
            }
        }
        .background(CP.paper)
        .coordinateSpace(name: "course")
        .onPreferenceChange(BandBottomKey.self) { bandBottom = $0 }
        .sheet(isPresented: $showingExport) {
            ExportSheet(model: model, mode: .courses)
        }
        #if DEBUG
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-cp-show-export") else { return }
            try? await Task.sleep(for: .seconds(1.5))
            showingExport = true
        }
        #endif
        .sheet(isPresented: $showingPreview) {
            CoursePreviewSheet(model: model).modifier(LargePreviewSheet())
        }
        .fileImporter(isPresented: $model.showsCourseImporter, allowedContentTypes: [.cakraProject] + LayerPanel.mapFileTypes) { result in
            if case let .success(url) = result { Task { await model.importCourseFile(from: url) } }
        }
        .alert("Courses outside this map", isPresented: Binding(get: { model.courseImportOutside != nil }, set: { if !$0 { model.courseImportOutside = nil } })) {
            Button("Undo import", role: .destructive) { model.undo() }
            Button("Keep", role: .cancel) {}
        } message: {
            Text(model.courseImportOutside ?? "")
        }
        // Object selected on the map → show its editor in the Objects tab.
        .onChange(of: model.selectedCourseItemID) { _, id in if id != nil { tab = .items } }
    }
}

enum CourseTab: String, CaseIterable {
    case courses = "Courses"
    case controls = "Controls"
    case items = "Objects"
    case descriptions = "Descriptions"
    case report = "Report"
}

// MARK: - Top bar

private struct CourseTopBar: View {
    @ObservedObject var model: WorkspaceModel
    @Binding var showingExport: Bool
    @Binding var showingPreview: Bool

    var body: some View {
        HStack(spacing: CP.Space.m) {
            // OCCA mark in the top-left corner of every page.
            AppMark().frame(width: 26, height: 26).accessibilityHidden(true)
            // Back: the same plain chevron as the Map workspace's back button.
            Button { model.closeCoursePlanner() } label: { Image(systemName: "chevron.left") }
                .buttonStyle(ToolButtonStyle(compact: true))
                .accessibilityLabel("Back to map workspace")
                .help("Back to map workspace")

            ControlFlagIcon(lineWidth: 1.8).frame(width: 18, height: 18).fixedSize()
            VStack(alignment: .leading, spacing: 2) {
                Text("Course Settings").font(.system(size: CP.fs(15), weight: .semibold)).foregroundStyle(CP.ink).lineLimit(1).fixedSize()
                Text(subtitle).font(CP.mono(12)).foregroundStyle(CP.inkMuted).lineLimit(1)
            }
            .layoutPriority(-1)
            Spacer(minLength: 0)
            // Enough width: icon + text; narrow screen (iPad portrait): icon only.
            ViewThatFits(in: .horizontal) {
                actions.labelStyle(.titleAndIcon)
                actions.labelStyle(.iconOnly)
            }
            .layoutPriority(1)
            Button("Export") { showingExport = true }
                .buttonStyle(PrimaryButtonStyle(compact: true))
                .lineLimit(1)
                .fixedSize()
                .keyboardShortcut("e", modifiers: .command)
                .disabled(model.courseSet.controls.isEmpty)
                .accessibilityIdentifier("courseExport")
        }
        .padding(.horizontal, CP.Space.m)
        .padding(.vertical, CP.Space.s)
        .background(CP.paper)
        .overlay(alignment: .bottom) { Rectangle().fill(CP.line).frame(height: 1) }
    }

    private var actions: some View {
        HStack(spacing: CP.Space.m) {
            SaveBadge(state: model.saveState)
            // History first (left), then course data in and out.
            ButtonGroup {
                Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(GroupedButtonStyle())
                    .disabled(!model.canUndo)
                    .keyboardShortcut("z", modifiers: .command)
                    .accessibilityLabel("Undo")
                    .help("Undo (⌘Z)")
                    .accessibilityIdentifier("courseUndo")
                GroupDivider()
                Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .buttonStyle(GroupedButtonStyle())
                    .disabled(!model.canRedo)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .accessibilityLabel("Redo")
                    .help("Redo (⇧⌘Z)")
            }
            // Import courses, preview the descriptions.
            ButtonGroup {
                Button { if LicenseManager.shared.require(.importMaps) { model.showsCourseImporter = true } } label: {
                    Label("Import Course", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(GroupedButtonStyle(tint: CP.lavender.strong))
                .help("Import controls and courses from an OCCA project (.occa), an OCAD course setting file (.ocd), or the course symbols of an OOM map (.omap, .xmap)")
                .accessibilityLabel("Import Course")
                .accessibilityIdentifier("importCourse")
                GroupDivider()
                Button { showingPreview = true } label: {
                    Label("Preview", systemImage: "eye")
                }
                .buttonStyle(GroupedButtonStyle(tint: CP.lavender.strong))
                .disabled(model.courseSet.controls.isEmpty)
                .keyboardShortcut("p", modifiers: .command)
                .accessibilityLabel("Preview control descriptions")
                .help("Preview control descriptions (⌘P)")
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private var subtitle: String {
        let set = model.courseSet
        let standard = model.project.sheet.scaleDenominator <= 5000 ? "ISSprOM" : "ISOM"
        let event = set.eventTitle.isEmpty ? model.project.name : set.eventTitle
        return "\(event) · 1:\(model.project.sheet.scaleDenominator) · \(standard) · \(set.courses.count) courses · \(set.controls.filter { $0.kind == .control }.count) controls"
    }
}

// MARK: - Tool rail

private struct CourseToolRail: View {
    @ObservedObject var model: WorkspaceModel
    @Binding var importingImage: Bool
    /// Mac: one row in the top toolbar strip.
    var horizontal = false

    var body: some View {
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: CP.Space.xs)) : AnyLayout(VStackLayout(spacing: CP.Space.xs))
        return layout {
            Button { model.useCourseTool(nil) } label: { Image(systemName: "hand.raised") }
                .buttonStyle(ToolButtonStyle(isActive: model.tool == .navigate))
                .keyboardShortcut("h", modifiers: [])
                .accessibilityLabel("Navigate")
                .help("Navigate")
            Button { model.useCourseMoveTool() } label: { Image(systemName: "cursorarrow") }
                .buttonStyle(ToolButtonStyle(isActive: model.tool == .control && model.courseEditMode == .move))
                .keyboardShortcut("v", modifiers: [])
                .accessibilityLabel("Move Tool")
                .help("Move Tool: select and move controls and course objects (V)")
            Button { model.useCourseNodeTool() } label: { Image(systemName: "point.3.filled.connected.trianglepath.dotted") }
                .buttonStyle(ToolButtonStyle(isActive: model.tool == .control && model.courseEditMode == .nodes))
                .keyboardShortcut("a", modifiers: [])
                .accessibilityLabel("Node Tool")
                .help("Node Tool: reshape lines, rectangles, areas and ellipses: drag a point, tap the outline to add one, double-tap a point to remove it (A)")
            divider
            place(.start, key: "s")
            place(.control, key: "k")
            place(.finish, key: "f")
            Button { model.useLegGapTool() } label: { Image(systemName: "scissors") }
                .buttonStyle(ToolButtonStyle(isActive: model.tool == .control && model.courseEditMode == .legGap))
                .keyboardShortcut("x", modifiers: [])
                .accessibilityLabel("Cut leg")
                .help("Cut leg: drag along a leg to cut that part of the course line; tap = short gap, tap a gap to close it (X)")
            divider
            item(.text, key: "t")
            item(.rectangle, key: "r")
            item(.ellipse, key: "e")
            item(.line, key: "l")
            // Starter: no images on course maps.
            Button { if LicenseManager.shared.require(.courseImages) { importingImage = true } } label: {
                Image(systemName: "photo.badge.plus").overlay(alignment: .bottomTrailing) { ToolLockBadge() }
            }
                .buttonStyle(ToolButtonStyle())
                .keyboardShortcut("i", modifiers: [])
                .accessibilityLabel("Add image")
                .help("Add JPG/PNG image (max. 10 MB, 8000 px, 10 images) (I)")
            divider
            Button { model.zoomToCourse() } label: { Image(systemName: "scope") }
                .buttonStyle(ToolButtonStyle())
                .accessibilityLabel("Zoom to course")
                .help("Zoom to course")
            Button { model.mapCommand = MapCommand(kind: .zoomToFrame) } label: { Image(systemName: "rectangle.dashed") }
                .buttonStyle(ToolButtonStyle())
                .accessibilityLabel("Zoom to frame")
                .help("Zoom to map frame")
        }
        .modifier(DockChrome())
        .fileImporter(isPresented: $importingImage, allowedContentTypes: [.jpeg, .png]) { result in
            if case let .success(url) = result { Task { await model.importCourseImage(from: url, at: nil) } }
        }
    }

    /// Course object tools (text, shapes).
    private func item(_ kind: CourseItem.Kind, key: Character) -> some View {
        let active = model.tool == .control && model.courseEditMode == .place && model.courseItemTool == kind
        return Button { model.useCourseItemTool(kind) } label: { Image(systemName: kind.systemImage) }
            .buttonStyle(ToolButtonStyle(isActive: active))
            .keyboardShortcut(KeyEquivalent(key), modifiers: [])
            .accessibilityLabel("\(kind.label) tool")
            .help("\(kind.label) (\(String(key).uppercased()))")
    }

    private func place(_ kind: ControlKind, key: Character) -> some View {
        let active = model.tool == .control && model.courseEditMode == .place && model.courseItemTool == nil && model.controlPlacement == kind
        return Button { model.useCourseTool(kind) } label: {
            ControlGlyph(kind: kind, color: active ? .white : Color(hexString: "#A626FF")).frame(width: 22, height: 22)
        }
        .buttonStyle(ToolButtonStyle(isActive: active))
        .keyboardShortcut(KeyEquivalent(key), modifiers: [])
        // The glyph is hidden from accessibility; inside the scrolling band SwiftUI then drops the whole button, so
        // the button describes itself.
        .accessibilityRepresentation {
            Button("Place \(kind.label)") { model.useCourseTool(kind) }
                .accessibilityAddTraits(active ? .isSelected : [])
        }
        .help("Place \(kind.label) (\(String(key).uppercased()))")
    }

    private var divider: some View {
        Rectangle().fill(CP.line)
            .frame(width: horizontal ? 1 : 28, height: horizontal ? 28 : 1)
            .padding(horizontal ? .horizontal : .vertical, CP.Space.xs)
    }
}

// MARK: - Bottom status: tool hint + map intensity

/// Status: floating panel at the bottom (iPad) or a row in the top toolbar strip (Mac).
private struct StatusChrome: ViewModifier {
    @Environment(\.docked) private var docked

    func body(content: Content) -> some View {
        if docked {
            content
                .padding(.horizontal, CP.Space.m)
                .padding(.vertical, CP.Space.xs)
                .overlay(alignment: .top) { Rectangle().fill(CP.line).frame(height: 1) }
        } else {
            content
                .padding(.horizontal, CP.Space.l)
                .padding(.vertical, CP.Space.s)
                .cpPanel()
        }
    }
}

private struct CourseStatusBar: View {
    @ObservedObject var model: WorkspaceModel

    var body: some View {
        HStack(spacing: CP.Space.l) {
            Text(hint).font(.system(size: CP.fs(13))).foregroundStyle(CP.inkMuted).lineLimit(2)
            Spacer(minLength: CP.Space.m)
            if let id = model.selectedControlID, let c = model.courseSet.control(id) {
                ControlSizeStepper(model: model, control: c)
            }
            Image(systemName: "map").foregroundStyle(CP.inkMuted)
                .help("Background: the drawn map. Satellite imagery is not used on the Course page.")
                .accessibilityLabel("Background: the drawn map, no satellite imagery")
            Image(systemName: "circle.lefthalf.filled").foregroundStyle(CP.inkMuted)
                .accessibilityHidden(true)
            Slider(value: $model.courseMapIntensity, in: 0.2...1)
                .frame(width: 130)
                .tint(CP.ink)
                .accessibilityLabel("Map intensity")
            Text(verbatim: "\(Int((model.courseMapIntensity * 100).rounded()))%").font(CP.mono(12)).foregroundStyle(CP.ink).frame(width: 40)
        }
        .modifier(StatusChrome())
    }

    private var hint: String {
        guard model.tool == .control else { return "Navigate: pan, pinch, rotate the map" }
        switch model.courseEditMode {
        case .move: return "Move Tool: tap a control or object to select it · drag = move · nothing new is placed"
        case .nodes:
            guard let item = model.selectedCourseItem, !item.nodes.isEmpty else {
                return "Node Tool: tap a line, rectangle, area or ellipse to show its points"
            }
            return item.canAddNodes
                ? "Node Tool (\(item.displayName)): drag a point · tap the outline = new point · double-tap a point = remove it"
                : "Node Tool (\(item.displayName)): drag a corner to resize"
        case .legGap:
            let name = model.selectedCourse.map { "course \($0.name)" } ?? "a course"
            return "Cut leg (\(name)): drag along a leg to cut that part · tap = short gap · tap a gap to close it"
        case .place: break
        }
        switch model.courseItemTool {
        case .text?: return "Text: tap the map to place text (edit it in the Objects tab) · drag object = move"
        case .rectangle?, .ellipse?: return "\(model.courseItemTool!.label): drag from corner to corner · drag object = move"
        case .line?: return "Line: drag from start point to end point · drag object = move"
        default: break
        }
        if model.controlPlacement == .control, let at = model.courseInsertIndex, let course = model.selectedCourse {
            let list = model.courseSet.controls(of: course)
            let after = list.indices.contains(at - 1) ? list[at - 1].label(in: model.courseSet) : "the start"
            return "Add to course \(course.name) after \(after): tap a grey control or the map · taps continue in order"
        }
        let target = model.selectedCourse.map { "course \($0.name)" } ?? "all controls"
        return "Tap the map: new \(model.controlPlacement.label.lowercased()) (\(target)) · drag = move"
    }
}

// MARK: - Course panel

struct CoursePlannerPanel: View {
    @ObservedObject var model: WorkspaceModel
    @Binding var tab: CourseTab
    @Binding var showingExport: Bool
    @Binding var showingPreview: Bool
    @Binding var importingImage: Bool
    @State private var editingControl: ControlPoint?
    @State private var renaming: Course?
    @State private var newName = ""
    @State private var eventTitle = ""
    @State private var organizer = ""
    /// Stable binding (not a new `.constant` each render) so the List doesn't reload every row.
    /// Rows picked in the control order (Edit), removed together.
    @State private var picked = Set<Int>()
    @State private var descriptionShare: ExportSheet.ShareItems?

    private var set: CourseSet { model.courseSet }

    var body: some View {
        VStack(spacing: 0) {
            // iPad: the narrower panel uses the side-panel tab strip (labels shrink to fit); Mac keeps its segmented control.
            Group {
                if CP.isMac {
                    Segmented("Course panel", selection: $tab, CourseTab.allCases.map { .init($0, $0.rawValue) })
                } else {
                    TabStrip(tabs: CourseTab.allCases, selection: $tab, idPrefix: "courseTab-") { $0.rawValue }
                }
            }
            .padding([.horizontal, .top], CP.Space.l)
            .padding(.bottom, CP.Space.s)

            switch tab {
            case .courses: coursesTab
            case .controls: controlsTab
            case .items: itemsTab
            case .descriptions: descriptionsTab
            case .report: reportTab
            }
        }
        .modifier(SidePanelChrome())
        .onAppear {
            eventTitle = set.eventTitle; organizer = set.organizer ?? ""
            #if DEBUG
            // Screenshots: `-cp-edit-control` opens the editor of the first control.
            if ProcessInfo.processInfo.arguments.contains("-cp-edit-control") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { editingControl = set.controls.first { $0.kind == .control } }
            }
            #endif
        }
        .sheet(item: $editingControl) { c in ControlEditor(model: model, controlID: c.id) }
        .renameDialog("Rename course", subtitle: renaming.map { "Current name: \($0.name)" }, placeholder: "Course name",
                      isPresented: renaming != nil, text: $newName,
                      onSave: {
                          let name = newName.trimmingCharacters(in: .whitespaces)
                          if let c = renaming, !name.isEmpty { model.updateCourse(c.id) { $0.name = name } }
                          renaming = nil
                      },
                      onCancel: { renaming = nil })
    }

    // MARK: Courses tab

    /// ScrollView + Equatable rows (not List): a data change only redraws the rows that changed.
    /// Performance test (Release): changing course data 89 ms → a few ms per change.
    private var coursesTab: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: CP.Space.l) {
                group("Event") {
                    VStack(alignment: .leading, spacing: CP.Space.s) {
                    TextField("Event name (e.g. Regional Sprint Championship 2026)", text: $eventTitle)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { model.setEventTitle(eventTitle) }
                        .onDisappear { if eventTitle != set.eventTitle { model.setEventTitle(eventTitle) } }
                    TextField("Organizer name (e.g. Makopala University …)", text: $organizer)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { model.setOrganizer(organizer) }
                        .onDisappear { model.setOrganizer(organizer) }
                        .accessibilityIdentifier("organizer")
                    Text("The organizer is printed below the event name on the control descriptions.")
                        .font(.system(size: CP.fs(11))).foregroundStyle(CP.inkMuted)
                        .padding(.bottom, CP.Space.xs)
                    }
                    .padding(.vertical, CP.Space.xs)
                }

                group("Courses (\(set.courses.count))") {
                    VStack(spacing: 0) {
                        courseCard(nil)
                        ForEach(set.courses) { c in
                            Divider().overlay(CP.line)
                            courseCard(c)
                        }
                        Divider().overlay(CP.line)
                        newCourseRow
                        Divider().overlay(CP.line)
                        Button { if LicenseManager.shared.require(.importMaps) { model.showsCourseImporter = true } } label: {
                            Label("Import Course…", systemImage: "square.and.arrow.down")
                                .font(.system(size: CP.fs(15), weight: .semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color(hexString: "#A626FF"))
                        .help(".occa, .ocd (OCAD course setting), .omap / .xmap (OOM course symbols)")
                        .accessibilityIdentifier("importCourseRow")
                    }
                }

                if let course = model.selectedCourse {
                    courseDetail(course)
                    courseControls(course)
                }
            }
            .padding(CP.Space.l)
        }
    }

    private var newCourseLabel: some View {
        Label("New course", systemImage: "plus.circle.fill")
            .font(.system(size: CP.fs(15), weight: .semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            .foregroundStyle(Color(hexString: "#A626FF"))
    }

    /// With existing courses: start empty (shared start and finish) or from another course's controls,
    /// so courses that only differ in a few controls keep the same circles, numbers, start and finish.
    @ViewBuilder private var newCourseRow: some View {
        if set.courses.isEmpty {
            Button { model.addCourse() } label: { newCourseLabel }
                .buttonStyle(.plain)
                .accessibilityIdentifier("newCourseRow")
        } else {
            SolidMenu(items: [.action("Empty course (shared start & finish)", icon: "plus") { model.addCourse() }, .divider]
                      + set.courses.map { c in
                          .action("Same controls as \(c.name)", icon: "plus.square.on.square") { model.addCourse(copying: c.id) }
                      }, width: 300) {
                newCourseLabel
            }
            .accessibilityIdentifier("newCourseRow")
            .help("New course: empty, or starting from the controls of an existing course")
        }
    }

    /// Inset-grouped style group: small title + card.
    private func group<Content: View, Accessory: View>(_ title: String, @ViewBuilder accessory: () -> Accessory = { EmptyView() },
                                                     @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: CP.Space.xs) {
            HStack {
                Text(title).font(.system(size: CP.fs(13), weight: .medium)).foregroundStyle(CP.inkMuted)
                Spacer()
                accessory()
            }
            .padding(.horizontal, CP.Space.xs)
            content()
                .padding(.horizontal, CP.Space.m)
                .padding(.vertical, CP.Space.xs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func courseCard(_ course: Course?) -> some View {
        let controls = course.map { set.controls(of: $0).filter { $0.kind == .control }.count } ?? set.controls.filter { $0.kind == .control }.count
        let subtitle = course.map { c in
            "\(c.kind == .score ? "Score" : Fmt.km(set.length(of: c))) · \(controls) controls · \(c.competitors) competitors"
        } ?? "\(controls) controls on the map"
        return CourseCardView(name: course?.name ?? "All controls", subtitle: subtitle, selected: model.selectedCourseID == course?.id,
                              isCourse: course != nil, outsideMap: course.map(model.isOutsideMap) ?? false) { model.selectedCourseID = course?.id }
            .equatable()
            .contextMenu {
                if let c = course {
                    Button { newName = c.name; renaming = c } label: { Label("Rename", systemImage: "pencil") }
                    Button { model.duplicateCourse(c.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                    Button { model.selectedCourseID = c.id; model.zoomToCourse() } label: { Label("Zoom to course", systemImage: "scope") }
                    Divider()
                    Button(role: .destructive) { model.deleteCourse(c.id) } label: { Label("Delete course", systemImage: "trash") }
                }
            }
    }

    private func courseDetail(_ course: Course) -> some View {
        group("Course \(course.name)", accessory: {
            SolidMenu(items: [
                .action("Rename", icon: "pencil") { newName = course.name; renaming = course },
                .action("Duplicate", icon: "plus.square.on.square") { model.duplicateCourse(course.id) },
            ] + set.courses.filter { $0.id != course.id }.map { other in
                .action("Use controls of \(other.name)", icon: "arrow.triangle.branch", section: "Controls") {
                    model.useControls(of: other.id, in: course.id)
                }
            } + [
                .divider,
                .action("Zoom to course", icon: "scope") { model.zoomToCourse() },
                .divider,
                .action("Delete course", icon: "trash", role: .destructive) { model.deleteCourse(course.id) },
            ], width: 220) {
                Image(systemName: "ellipsis.circle").font(.system(size: CP.fs(17))).foregroundStyle(CP.sage.strong)
                    .frame(width: 30, height: 30).contentShape(Rectangle())
            }
                .accessibilityLabel("Course menu \(course.name)")
                .help("Course menu \(course.name)")
        }) {
            VStack(alignment: .leading, spacing: CP.Space.s) {
                CourseNameField(model: model, course: course)
                    .id(course.id)
                    .padding(.top, CP.Space.xs)
                Segmented("Type", selection: Binding(get: { course.kind }, set: { k in model.updateCourse(course.id) { $0.kind = k } }),
                          CourseKind.allCases.map { .init($0, $0.label) })
                .padding(.top, CP.Space.xs)
                HStack {
                    stat(course.kind == .score ? "Score" : Fmt.km(set.length(of: course)), "length")
                    Spacer()
                    stat("\(set.controls(of: course).filter { $0.kind == .control }.count)", "controls")
                    Spacer()
                    stat(course.climbM.map { "\($0) m" } ?? "–", "climb")
                }
                Divider().overlay(CP.line)
                Stepper(value: Binding(get: { course.competitors }, set: { v in model.updateCourse(course.id) { $0.competitors = max(0, v) } }),
                        in: 0...5000, step: 5) {
                    HStack {
                        Text("Competitors")
                        Spacer()
                        Text(verbatim: "\(course.competitors)").font(CP.mono(14))
                    }
                }
                .accessibilityLabel("Number of competitors")
                Stepper(value: Binding(get: { course.climbM ?? 0 }, set: { v in model.updateCourse(course.id) { $0.climbM = v > 0 ? v : nil } }),
                        in: 0...3000, step: 5) {
                    HStack {
                        Text("Climb")
                        Spacer()
                        Text(verbatim: "\(course.climbM ?? 0) m").font(CP.mono(14))
                    }
                }
                .padding(.bottom, CP.Space.xs)
            }
        }
    }

    private func courseControls(_ course: Course) -> some View {
        let list = set.controls(of: course)
        let legs = set.legLengths(of: course)
        var n = 0
        let numbers: [String] = list.map { c in
            guard c.kind == .control else { return "" }
            n += 1
            return course.kind == .score ? "" : "\(n)"
        }
        return VStack(alignment: .leading, spacing: CP.Space.xs) {
            group("Control order") {
                VStack(spacing: 0) {
                    if list.isEmpty {
                        Text("Select Start in the left rail and tap the map, then Control, and end with Finish.")
                            .font(.system(size: CP.fs(13))).foregroundStyle(CP.inkMuted).padding(.vertical, CP.Space.s)
                    }
                    ForEach(Array(list.enumerated()), id: \.offset) { i, c in
                        if i > 0 { Divider().overlay(CP.line) }
                        HStack(spacing: CP.Space.xs) {
                            Button { if picked.contains(i) { picked.remove(i) } else { picked.insert(i) } } label: {
                                Image(systemName: picked.contains(i) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(picked.contains(i) ? Color(hexString: "#A626FF") : CP.inkMuted)
                            }
                            .accessibilityLabel("Select \(c.label(in: set))")
                            .help("Select \(c.label(in: set))")
                            controlRow(c, number: numbers[i], detail: i > 0 && course.kind == .normal ? "\(Int(legs[i - 1].rounded())) m" : nil)
                            if c.kind != .finish {
                                Button { model.beginInsert(after: i) } label: {
                                    Image(systemName: model.courseInsertIndex == i + 1 ? "plus.circle.fill" : "plus.circle")
                                }
                                .accessibilityLabel("Add control after \(c.label(in: set))")
                                .help("Add control after \(c.label(in: set)): tap a grey control or the map")
                            }
                            Group {
                                Button { model.moveSelectedCourseControls(from: [i], to: i - 1) } label: { Image(systemName: "arrow.up") }
                                    .disabled(i == 0)
                                    .accessibilityLabel("Move up \(c.label(in: set))")
                                    .help("Move up \(c.label(in: set))")
                                Button { model.moveSelectedCourseControls(from: [i], to: i + 2) } label: { Image(systemName: "arrow.down") }
                                    .disabled(i == list.count - 1)
                                    .accessibilityLabel("Move down \(c.label(in: set))")
                                    .help("Move down \(c.label(in: set))")
                                Button(role: .destructive) { model.removeFromSelectedCourse(at: i) } label: { Image(systemName: "minus.circle.fill") }
                                    .accessibilityLabel("Remove \(c.label(in: set)) from course")
                                    .help("Remove \(c.label(in: set)) from course")
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            if !list.isEmpty {
                HStack(spacing: CP.Space.s) {
                    Button(picked.count == list.count ? "Select none" : "Select all") {
                        picked = picked.count == list.count ? [] : Set(list.indices)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        model.removeFromSelectedCourse(at: IndexSet(picked))
                        picked = []
                    } label: {
                        Label(picked.isEmpty ? "Remove from course" : "Remove \(picked.count) from course", systemImage: "minus.circle")
                    }
                    .disabled(picked.isEmpty)
                    .accessibilityIdentifier("removePickedControls")
                }
                .font(.system(size: CP.fs(13), weight: .semibold))
                .buttonStyle(.borderless)
                .padding(.horizontal, CP.Space.xs)
            }
            Color.clear.frame(height: 0)
                .onChange(of: course.controlIDs) { _, _ in picked = [] }
                .onChange(of: course.id) { _, _ in picked = [] }
            Text("Tap a row for the code and IOF description · ○ pick controls to remove together · ⊕ adds the next tapped control after that row · ↑ ↓ change the order · ⊖ removes one. Removed controls stay on the map in grey.")
                .font(.system(size: CP.fs(12))).foregroundStyle(CP.inkMuted)
                .padding(.horizontal, CP.Space.xs)
        }
    }

    private func controlRow(_ c: ControlPoint, number: String, detail: String?) -> some View {
        ControlRowView(control: c, label: c.label(in: set), number: number, detail: detail,
                       selected: model.selectedControlID == c.id) {
            model.selectedControlID = c.id
            editingControl = c
        }
        .equatable()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: value).font(CP.mono(17, weight: .semibold)).foregroundStyle(CP.ink)
            Text(label).font(.system(size: CP.fs(11))).foregroundStyle(CP.inkMuted)
        }
    }

    // MARK: Controls tab

    private var controlsTab: some View {
        let loads = Dictionary(uniqueKeysWithValues: set.controlLoads().map { ($0.controlID, $0) })
        return List {
            Section {
                Stepper(value: Binding(get: { set.firstCode }, set: { v in model.editCourses { $0.firstCode = v } }), in: 31...200) {
                    HStack {
                        Text("First code")
                        Spacer()
                        Text(verbatim: "\(set.firstCode)").font(CP.mono(14))
                    }
                }
                Toggle("Skip codes that read differently upside down (66/99, 68/89)",
                       isOn: Binding(get: { set.avoidAmbiguousCodes }, set: { on in model.editCourses { $0.avoidAmbiguousCodes = on } }))
                    .tint(CP.sage.strong)
                Button { model.renumberControls() } label: { Label("Renumber all codes", systemImage: "number") }
                    .disabled(set.controls.isEmpty)
            } header: { Text("Code numbering") } footer: {
                Text("Renumbering follows course order (first course first). Codes 31–255 match SPORTident/Emit units.")
            }

            sizeSection

            Section {
                if set.controls.isEmpty {
                    Text("No controls yet. Select Control in the left rail and tap the map.").font(.system(size: CP.fs(13))).foregroundStyle(CP.inkMuted)
                }
                ForEach(set.controls) { c in
                    let using = set.courses.filter { $0.controlIDs.contains(c.id) }.map(\.name)
                    let visits = loads[c.id]?.visits ?? 0
                    controlRow(c, number: "", detail: using.isEmpty ? "unused" : "\(using.joined(separator: ",")) · \(visits)")
                }
                .onDelete { idx in idx.map { set.controls[$0].id }.forEach(model.deleteControl) }
            } header: { Text("All controls (\(set.controls.count))") } footer: {
                Text("Right: courses using it · number of competitors. Swipe left to delete from the map and all courses.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .textCase(nil)
    }

    private var sizeSection: some View {
        let a = set.effectiveAppearance
        let custom = set.controls.filter { $0.sizeFactor != nil }.count
        return Section {
            percentStepper("Control circle, start, finish", a.controlScale) { v in model.updateAppearance { $0.controlScale = v } }
            percentStepper("Control number", a.numberScale) { v in model.updateAppearance { $0.numberScale = v } }
            percentStepper("Line width", a.lineScale) { v in model.updateAppearance { $0.lineScale = v } }
            if !a.isStandard || custom > 0 {
                Button { model.resetAllControlSizes() } label: { Label("Reset to IOF standard", systemImage: "arrow.counterclockwise") }
            }
        } header: { Text("Course symbol size").textCase(nil) } footer: {
            let base = model.courseStyle
            let scale = model.project.sheet.scaleDenominator, std = model.project.sheet.mapStandard, k = std.enlargement(scale: scale)
            Text("100% = \(std.label) standard\(k > 1.001 ? " enlarged to \(Int((k * 100).rounded()))% for 1:\(scale)" : ""): circle \(Fmt.mm(base.controlDiameterMM, decimals: 1)), start \(Fmt.mm(base.startSideMM, decimals: 1)), number \(Fmt.mm(base.numberHeightMM, decimals: 1)), line \(Fmt.mm(base.lineWidthMM)).\(custom > 0 ? " \(custom) controls have their own size (set in the control editor)." : "")")
        }
    }

    private func percentStepper(_ title: String, _ value: Double, set: @escaping (Double) -> Void) -> some View {
        Stepper(value: Binding(get: { value }, set: set), in: CourseAppearance.range, step: 0.05) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: "\(Int((value * 100).rounded()))%").font(CP.mono(14))
                    .foregroundStyle(abs(value - 1) < 0.001 ? CP.inkMuted : CP.ink)
            }
        }
        .accessibilityLabel("\(title), \(Int((value * 100).rounded())) percent")
    }

    /// Descriptions-only PDF at print size (one page per course), shared like the other exports.
    private func exportDescriptions(_ courses: [Course?]) {
        let layout = set.effectivePrintLayout
        let sheets = courses.map { DescriptionSheet(set, course: $0) }
        let data = GeoPDFExporter.descriptionsDocument(sheets, layout: layout, title: set.eventTitle.isEmpty ? model.project.name : set.eventTitle)
        let suffix = courses.count == 1 ? safeFileName(courses[0]?.name ?? "All controls") : "All courses"
        let dir = TempExports.newDirectory()
        let url = dir.appendingPathComponent("\(safeFileName(model.project.name))_Descriptions_\(suffix).pdf")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: url)
            descriptionShare = ExportSheet.ShareItems(urls: [url])
        } catch {
            model.notice = "Couldn't write PDF: \(error.localizedDescription)"
        }
    }

    // MARK: Descriptions tab

    private var descriptionsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CP.Space.m) {
                if set.controls.isEmpty {
                    Text("Place controls and create a course first in the Courses tab.").font(.system(size: CP.fs(13))).foregroundStyle(CP.inkMuted)
                } else {
                    // "All controls" (master) = selectedCourseID nil, same as the selection in the Courses tab.
                    Segmented("Course", selection: Binding(get: { model.selectedCourseID }, set: { model.selectedCourseID = $0 }),
                              [.init(UUID?.none, "All controls")] + set.courses.map { .init(UUID?.some($0.id), $0.name) })
                    let course = model.selectedCourse
                    let sheet = DescriptionSheet(set, course: course)
                    DescriptionSheetView(sheet: sheet,
                                         symbols: set.effectivePrintLayout.descriptionSymbols,
                                         ink: set.effectivePrintLayout.descriptionColor == .purple
                                            ? Color(hexString: set.effectivePrintLayout.descriptionColor.hex) : CP.ink) { index in
                        let list = course.map { set.controls(of: $0) } ?? DescriptionSheet.allControlsOrder(set)
                        if list.indices.contains(index) { editingControl = list[index] }
                    }
                    Text(course == nil
                         ? "All controls (master): codes in column B, sorted by code, no legs. Tap a row to edit the description (columns C–H)."
                         : "Tap a row to edit the description (columns C–H). IOF 2024 symbols; printed on the competition map (set position, columns, and style in Print layout).")
                        .font(.system(size: CP.fs(12))).foregroundStyle(CP.inkMuted)
                    // Side by side, same size: preview (as printed) and export.
                    HStack(spacing: CP.Space.s) {
                        Button { showingPreview = true } label: {
                            Label("Preview", systemImage: "eye")
                                .foregroundStyle(Color(hexString: "#A626FF"))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                        .accessibilityLabel("Preview description PDF")
                        .help("Preview the competition map with descriptions, as printed")
                        Button { showingExport = true } label: {
                            Label("Export PDF…", systemImage: "doc.richtext")
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PrimaryButtonStyle(compact: true))
                        .help("Export the competition map PDF with control descriptions")
                    }
                    // Descriptions only, at print size (page = the description block), to print small and cut out.
                    SolidMenu(items: [
                        .action("\(course?.name ?? "All controls") only", icon: "doc") { exportDescriptions([course]) },
                        .action("All courses (one page each)", icon: "doc.on.doc", disabled: set.courses.isEmpty) {
                            exportDescriptions(set.courses.map { Optional($0) })
                        },
                    ], width: 300, plain: false) {
                        Label("Descriptions only PDF…", systemImage: "list.number")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                    .accessibilityIdentifier("descriptionsOnlyPDF")
                    .help("Export only the control descriptions, at print size (box size from Print layout)")
                    .sheet(item: $descriptionShare) { ActivityView(items: $0.urls) }
                    if let course {
                        Divider().overlay(CP.line).padding(.vertical, CP.Space.xs)
                        DescriptionCourseSection(model: model, course: course)
                            .id(course.id)
                    }
                    Divider().overlay(CP.line).padding(.vertical, CP.Space.xs)
                    PrintLayoutSection(model: model, sheet: sheet)
                }
            }
            .padding(CP.Space.l)
        }
    }

    // MARK: Objects tab (text, shapes, images)

    /// One IOF course symbol in the Objects tab grid: sample + code; lavender when it's the active tool.
    private func iofSymbolCell(_ kind: CourseItem.Kind) -> some View {
        let active = model.tool == .control && model.courseEditMode == .place && model.courseItemTool == kind
        let code = kind.label.split(separator: " ").first.map(String.init) ?? ""
        return Button { model.useCourseItemTool(kind) } label: {
            VStack(spacing: 2) {
                if let symbol = CourseItem.iofSymbol(for: kind, sheet: model.project.sheet) {
                    SymbolSwatch(symbol: symbol, size: CGSize(width: 34, height: 28))
                } else {
                    Image(systemName: kind.systemImage).frame(width: 34, height: 28)
                }
                Text(verbatim: code)
                    .font(CP.mono(9, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? CP.lavender.strong : CP.ink)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(active ? CP.lavender.fill : Color.clear, in: RoundedRectangle(cornerRadius: CP.Radius.control))
            .overlay(RoundedRectangle(cornerRadius: CP.Radius.control).strokeBorder(active ? CP.lavender.strong : Color.clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.label)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("iofSymbol-\(code)")
        .help(kind.label)
    }

    private var itemsTab: some View {
        let items = set.allItems
        return ScrollViewReader { proxy in ScrollView {
            VStack(alignment: .leading, spacing: CP.Space.l) {
                group("Add to map") {
                    HStack(spacing: CP.Space.s) {
                        ForEach([CourseItem.Kind.text, .rectangle, .ellipse, .line], id: \.self) { kind in
                            Button { model.useCourseItemTool(kind) } label: {
                                Label(kind.label, systemImage: kind.systemImage).labelStyle(.iconOnly).frame(maxWidth: .infinity)
                            }
                            .buttonStyle(PastelButtonStyle(tone: model.tool == .control && model.courseItemTool == kind ? CP.lavender : CP.sand))
                            .accessibilityLabel("Add \(kind.label)")
                            .help("Add \(kind.label)")
                        }
                        Button { if LicenseManager.shared.require(.courseImages) { importingImage = true } } label: {
                            Label("Image", systemImage: "photo.badge.plus").labelStyle(.iconOnly).frame(maxWidth: .infinity)
                                .overlay(alignment: .topTrailing) { ToolLockBadge() }
                        }
                        .buttonStyle(PastelButtonStyle(tone: CP.sand))
                        .accessibilityLabel("Add image")
                        .help("Add image")
                    }
                    .padding(.vertical, CP.Space.xs)
                    // IOF course symbols as a grid of samples (like the Symbols panel): tap = use that symbol.
                    VStack(alignment: .leading, spacing: CP.Space.xs) {
                        Text("IOF course symbols").font(.system(size: CP.fs(12), weight: .medium)).foregroundStyle(CP.inkMuted)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: CP.Space.xs), count: 5), spacing: CP.Space.xs) {
                            ForEach(CourseItem.Kind.iofSymbols, id: \.self) { kind in iofSymbolCell(kind) }
                        }
                    }
                    .padding(.vertical, CP.Space.xs)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("courseIOFSymbols")
                    Text("Text and point symbols: tap the map. Rectangle/ellipse/line, routes and out-of-bounds areas: drag on the map. Image: JPG/PNG max. 10 MB, 8000 px, 10 images per project. All objects can be dragged to move them.")
                        .font(.system(size: CP.fs(11))).foregroundStyle(CP.inkMuted)
                        .padding(.bottom, CP.Space.xs)
                }
                group("Objects (\(items.count)) · top of the list = front") {
                    if items.isEmpty {
                        Text("No text, shapes, or images yet.").font(.system(size: CP.fs(13))).foregroundStyle(CP.inkMuted).padding(.vertical, 8)
                    }
                    VStack(spacing: CP.Space.xs) {
                        ForEach(items.reversed()) { it in objectRow(it).id(it.id) }
                    }
                }
            }
            .padding(CP.Space.l)
        }
        // Selecting an object (on the map or in the list) brings its row, with the editor open, into view.
        .onChange(of: model.selectedCourseItemID) { _, id in
            guard let id else { return }
            // After the row (new objects) and its editor are laid out.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(120))
                guard model.selectedCourseItemID == id else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .top) }
            }
        }
        .onAppear { if let id = model.selectedCourseItemID { proxy.scrollTo(id, anchor: .top) } }
        // The keyboard of a new text makes the panel shorter: keep the open editor in view.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
            guard let id = model.selectedCourseItemID else { return }
            withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .top) }
        }
        }
    }

    /// One object in the list. The selected object opens its editor right under its row; tapping the row again
    /// (or Done) closes it.
    private func objectRow(_ it: CourseItem) -> some View {
        let selected = model.selectedCourseItemID == it.id
        let accent = Color(hexString: it.colorHex ?? "#A626FF")
        let shape = RoundedRectangle(cornerRadius: CP.Radius.control, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { model.selectedCourseItemID = selected ? nil : it.id }
            } label: {
                HStack(spacing: CP.Space.m) {
                    Image(systemName: it.kind.systemImage).foregroundStyle(accent).frame(width: 22)
                    Text(it.displayName.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: CP.fs(14), weight: selected ? .semibold : .regular))
                        .foregroundStyle(CP.ink).lineLimit(1)
                    Spacer(minLength: CP.Space.s)
                    Text(Self.scopeLabel(it, in: set)).font(.system(size: CP.fs(11))).foregroundStyle(CP.inkMuted).lineLimit(1)
                    layerButtons(it)
                    Image(systemName: "chevron.right")
                        .font(.system(size: CP.fs(11), weight: .semibold))
                        .foregroundStyle(CP.inkMuted)
                        .rotationEffect(.degrees(selected ? 90 : 0))
                }
                .padding(.horizontal, CP.Space.s)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(it.kind.label) \(it.displayName)")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("courseItemRow")
            .help(selected ? "Close" : "Edit \(it.kind.label.lowercased())")
            .contextMenu {
                Button { model.duplicateCourseItem(it.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                Button(role: .destructive) { model.deleteCourseItem(it.id) } label: { Label("Delete", systemImage: "trash") }
            }
            if selected, let item = model.selectedCourseItem {
                Divider().padding(.horizontal, CP.Space.s)
                // Own identity (not the row's id, which is the scroll target), so each object gets a fresh editor.
                CourseItemEditor(model: model, item: item)
                    .id("editor-\(item.id.uuidString)")
                    .padding(.horizontal, CP.Space.s)
                    .padding(.bottom, CP.Space.xs)
                    .transition(.opacity)
            }
        }
        .background(selected ? Color(hexString: "#A626FF").opacity(0.06) : Color.clear, in: shape)
        .overlay(shape.strokeBorder(selected ? Color(hexString: "#A626FF").opacity(0.35) : Color.clear))
        .clipShape(shape)
    }

    /// ↑ one layer up (toward the front), ↓ one layer down. The list shows the front object first.
    private func layerButtons(_ it: CourseItem) -> some View {
        let all = set.allItems
        let i = all.firstIndex { $0.id == it.id } ?? 0
        return HStack(spacing: 2) {
            Button { model.moveCourseItem(it.id, .forward) } label: { Image(systemName: "arrow.up") }
                .disabled(i >= all.count - 1)
                .accessibilityLabel("Bring \(it.displayName) forward")
                .help("Bring forward (one layer up)")
            Button { model.moveCourseItem(it.id, .backward) } label: { Image(systemName: "arrow.down") }
                .disabled(i == 0)
                .accessibilityLabel("Send \(it.displayName) backward")
                .help("Send backward (one layer down)")
        }
        .font(.system(size: CP.fs(12), weight: .semibold))
        .buttonStyle(.borderless)
    }

    /// "All courses" or the names of the courses the object appears on.
    static func scopeLabel(_ item: CourseItem, in set: CourseSet) -> String {
        guard let ids = item.scope else { return "All courses" }
        let names = ids.compactMap { set.course($0)?.name }
        return names.isEmpty ? "Not shown" : names.joined(separator: ", ")
    }

    // MARK: Report tab

    private var reportTab: some View {
        let loads = set.controlLoads().filter { $0.courseCount > 0 }.sorted { $0.visits > $1.visits }
        let legs = set.sharedLegLoads()
        let warnings = set.warnings()
        return ScrollView {
            // Lazy: control load rows not yet visible aren't created (60+ controls).
            LazyVStack(alignment: .leading, spacing: CP.Space.l) {
                reportTitle("Course summary")
                Grid(alignment: .leading, horizontalSpacing: CP.Space.m, verticalSpacing: CP.Space.xs) {
                    GridRow {
                        ForEach(["Course", "Length", "Climb", "Controls", "Competitors"], id: \.self) {
                            Text($0).font(.system(size: CP.fs(11), weight: .semibold)).foregroundStyle(CP.inkMuted)
                        }
                    }
                    ForEach(set.courses) { c in
                        GridRow {
                            Text(c.name).font(.system(size: CP.fs(13), weight: .medium)).lineLimit(1)
                            Text(verbatim: c.kind == .score ? "Score" : Fmt.km(set.length(of: c))).font(CP.mono(12))
                            Text(verbatim: c.climbM.map { "\($0) m" } ?? "–").font(CP.mono(12))
                            Text(verbatim: "\(set.controls(of: c).filter { $0.kind == .control }.count)").font(CP.mono(12))
                            Text(verbatim: "\(c.competitors)").font(CP.mono(12))
                        }
                    }
                }
                if set.courses.isEmpty { Text("No courses yet.").font(.system(size: CP.fs(13))).foregroundStyle(CP.inkMuted) }

                reportTitle("Competitor load per control")
                if loads.isEmpty {
                    Text("Enter the number of competitors per course to calculate each control's load.").font(.system(size: CP.fs(13))).foregroundStyle(CP.inkMuted)
                } else {
                    let maxVisits = max(loads.first?.visits ?? 1, 1)
                    ForEach(loads, id: \.controlID) { l in
                        HStack(spacing: CP.Space.s) {
                            Text(verbatim: set.control(l.controlID)?.label(in: set) ?? "?").font(CP.mono(12, weight: .semibold)).frame(width: 34, alignment: .leading)
                            // Fixed bar width (no GeometryReader per row).
                            RoundedRectangle(cornerRadius: 3).fill(Color(hexString: "#A626FF").opacity(0.55))
                                .frame(width: max(2, 200 * Double(l.visits) / Double(maxVisits)), height: 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(verbatim: "\(l.visits)").font(CP.mono(12)).frame(width: 44, alignment: .trailing)
                            Text(verbatim: "\(l.courseCount)×").font(CP.mono(11)).foregroundStyle(CP.inkMuted).frame(width: 26, alignment: .trailing)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Control \(set.control(l.controlID)?.label(in: set) ?? ""), \(l.visits) competitors, \(l.courseCount) courses")
                    }
                }

                if !legs.isEmpty {
                    reportTitle("Shared legs")
                    ForEach(legs, id: \.self) { l in
                        HStack {
                            Text(verbatim: "\(set.control(l.from)?.label(in: set) ?? "?")–\(set.control(l.to)?.label(in: set) ?? "?")").font(CP.mono(12, weight: .semibold))
                            Text("\(l.courseCount) courses").font(.system(size: CP.fs(12))).foregroundStyle(CP.inkMuted)
                            Spacer()
                            Text(verbatim: "\(l.visits) competitors").font(CP.mono(12))
                        }
                    }
                }

                reportTitle("Checks")
                if warnings.isEmpty {
                    Label("No issues", systemImage: "checkmark.circle").foregroundStyle(CP.sage.strong).font(.system(size: CP.fs(13)))
                } else {
                    VStack(alignment: .leading, spacing: CP.Space.xs) {
                        ForEach(warnings, id: \.self) { Text("• \($0)").font(.system(size: CP.fs(12))).foregroundStyle(CP.ink) }
                    }
                    .padding(CP.Space.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(CP.butter.fill, in: RoundedRectangle(cornerRadius: CP.Radius.control))
                }

                Button { showingExport = true } label: {
                    Label("Export course…", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(set.controls.isEmpty)
                Text("IOF XML 3.0 (MeOS, OE/SportSoftware, SI Config, Purple Pen, OCAD), course map PDF + descriptions, PNG + world file.")
                    .font(.system(size: CP.fs(11))).foregroundStyle(CP.inkMuted)
            }
            .padding(CP.Space.l)
        }
    }

    private func reportTitle(_ s: String) -> some View {
        Text(s).font(.system(size: CP.fs(15), weight: .semibold)).foregroundStyle(CP.ink)
    }
}

// MARK: - Course name

/// Course name that can be typed directly; saved on Return, on focus change, or when the panel closes.
private struct CourseNameField: View {
    @ObservedObject var model: WorkspaceModel
    let course: Course
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: CP.Space.s) {
            Text("Name").foregroundStyle(CP.inkMuted)
            TextField("Course name (e.g. Men Elite)", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(commit)
                .accessibilityIdentifier("courseName")
        }
        .font(.system(size: CP.fs(14)))
        .onAppear { name = course.name }
        .onChange(of: course.name) { _, v in if !focused { name = v } }
        .onChange(of: focused) { _, f in if !f { commit() } }
        .onDisappear(perform: commit)
    }

    private func commit() {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let current = model.courseSet.course(course.id) else { return }
        if n.isEmpty { name = current.name; return }
        if n != current.name { model.updateCourse(course.id) { $0.name = n } }
    }
}

// MARK: - Description sheet (preview)

/// Description table as printed: column A (number), B (code), then IOF symbols C–H (or text);
/// 14.1 / 15.x / 16.x as full-width rows; thick lines after every 3rd control and around special instructions.
struct DescriptionSheetView: View {
    let sheet: DescriptionSheet
    var symbols = true
    /// Ink color (black or course purple), same as the printout.
    var ink: Color = CP.ink
    /// Tapped row's index in the course's control list (`Row.controlIndex`); special rows are not tappable.
    var onTapControl: (Int) -> Void = { _ in }

    var body: some View {
        let cell: CGFloat = 42
        VStack(spacing: 0) {
            // Same as the printout: title and organizer bold, all heading lines left-aligned, long text wraps (row grows).
            ForEach(Array([(sheet.title, CP.fs(14), true, sheet.titleAlignment), (sheet.organizer, CP.fs(13), true, sheet.organizerAlignment),
                           (sheet.classes, CP.fs(13), false, sheet.classesAlignment)]
                .filter { !$0.0.isEmpty }.enumerated()), id: \.offset) { _, h in
                Text(h.0).font(.system(size: h.1, weight: h.2 ? .semibold : .regular)).multilineTextAlignment(Self.textAlignment(h.3))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: cell, alignment: Self.alignment(h.3))
                    .overlay(alignment: .bottom) { line(2.5) }
            }
            // Course A–C | length D–F | climb G–H: the thick lines continue the C|D and F|G columns (IOF sample sheet).
            GeometryReader { g in
                let u = g.size.width / 8
                HStack(spacing: 0) {
                    Text(sheet.courseName).font(.system(size: CP.fs(14), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, 6).frame(width: u * 3, alignment: Self.alignment(sheet.courseNameAlignment))
                    Text(sheet.lengthText).font(CP.mono(13)).frame(width: u * 3).overlay(alignment: .leading) { vline(2.5) }
                    Text(sheet.climbText).font(CP.mono(13)).frame(width: u * 2).overlay(alignment: .leading) { vline(2.5) }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: cell)
            .overlay(alignment: .bottom) { line(2.5) }
            ForEach(Array(sheet.rows.enumerated()), id: \.offset) { i, row in
                Button { if let k = row.controlIndex { onTapControl(k) } } label: {
                    Group {
                        if row.isFullWidth(symbols: symbols) {
                            if symbols, let shapes = IOFPictogram.rowShapes(row) {
                                IOFSymbolView(shapes: shapes, color: ink, unitsWide: IOFPictogram.rowUnits)
                            } else {
                                Text(row.text).font(.system(size: CP.fs(13))).lineLimit(2).minimumScaleFactor(0.8)
                                    .padding(.horizontal, 6)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            }
                        } else {
                            HStack(spacing: 0) {
                                Group {
                                    switch row.kind {
                                    case .control: Text(row.number).font(.system(size: CP.fs(17), weight: .medium))
                                    default: ControlGlyph(kind: row.kind, color: ink, startPointsRight: true).frame(width: 24, height: 24)
                                    }
                                }
                                .frame(maxWidth: symbols ? .infinity : cell, maxHeight: .infinity)
                                Text(row.code).font(.system(size: CP.fs(17), weight: .medium)).frame(maxWidth: symbols ? .infinity : cell, maxHeight: .infinity)
                                    .overlay(alignment: .leading) { vline() }
                                if symbols {
                                    symbolCells(row)
                                } else {
                                    Text(row.text).font(.system(size: CP.fs(13))).lineLimit(2).minimumScaleFactor(0.8)
                                        .padding(.horizontal, 6)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                                        .overlay(alignment: .leading) { vline() }
                                }
                            }
                        }
                    }
                    .frame(height: cell)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(row.controlIndex == nil)
                .overlay(alignment: .bottom) { if i < sheet.rows.count - 1 { line(row.thickBelow ? 2.5 : 1) } }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(row.special != nil ? "Row \(row.text)" : "Row \(row.number) \(row.code) \(row.text)")
                .help(row.special != nil ? row.text : "Row \(row.number) \(row.code) \(row.text)")
            }
        }
        .foregroundStyle(ink)
        .background(Color.white.opacity(0.0001))
        .overlay(Rectangle().strokeBorder(ink, lineWidth: 2.5))
    }

    static func alignment(_ a: CoursePrintLayout.HeadingAlignment) -> Alignment {
        switch a {
        case .left: return .leading
        case .center: return .center
        case .right: return .trailing
        }
    }

    static func textAlignment(_ a: CoursePrintLayout.HeadingAlignment) -> TextAlignment {
        switch a {
        case .left: return .leading
        case .center: return .center
        case .right: return .trailing
        }
    }

    /// Columns C–H; thick lines after C and F like the IOF sheet.
    @ViewBuilder private func symbolCells(_ row: DescriptionSheet.Row) -> some View {
        let d = row.description
        let cols: [[IOFPictogram.Shape]?] = [IOFPictogram.shapes(d.which), IOFPictogram.shapes(d.feature), IOFPictogram.shapes(d.appearance),
                                             IOFPictogram.dimensionShapes(d.dimension), IOFPictogram.shapes(d.location), IOFPictogram.shapes(d.other)]
        ForEach(0..<6, id: \.self) { k in
            ZStack {
                // Unfilled columns are left empty.
                if let shapes = cols[k] { IOFSymbolView(shapes: shapes, color: ink).padding(5) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .leading) { vline(k == 1 || k == 4 ? 2 : 1) }
        }
    }

    private func line(_ w: CGFloat) -> some View { Rectangle().fill(ink).frame(height: w) }
    private func vline(_ w: CGFloat = 1) -> some View { Rectangle().fill(ink).frame(width: w) }
}

/// One IOF description symbol (shape from CakraCore, same as the PDF output). `unitsWide` 8 = a full-width row.
struct IOFSymbolView: View {
    let shapes: [IOFPictogram.Shape]
    var color: Color = Color(uiColor: .label)
    var unitsWide: CGFloat = 1

    var body: some View {
        Canvas { ctx, size in
            let unit = min(size.height, size.width / unitsWide)
            let rect = CGRect(x: (size.width - unit * unitsWide) / 2, y: (size.height - unit) / 2, width: unit * unitsWide, height: unit)
            ctx.withCGContext { cg in
                IOFPictogram.draw(shapes, in: cg, rect: rect, flipped: true, color: UIColor(color).cgColor)
            }
            for case let .text(str, at, rel) in shapes {
                ctx.draw(Text(str).font(.system(size: rel * unit, weight: .medium)).foregroundStyle(color),
                         at: CGPoint(x: rect.minX + at.x * unit, y: rect.maxY - at.y * unit))
            }
        }
        .accessibilityHidden(true)
    }

    /// Icon for the symbol picker menu.
    @MainActor static func image(_ id: String) -> Image? {
        if let img = cache[id] { return Image(uiImage: img) }
        guard let shapes = IOFPictogram.shapes(id) else { return nil }
        let size = CGSize(width: 26, height: 26)
        let img = UIGraphicsImageRenderer(size: size).image { r in
            IOFPictogram.draw(shapes, in: r.cgContext, rect: CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2),
                              flipped: true, color: UIColor.black.cgColor)
        }.withRenderingMode(.alwaysTemplate)
        cache[id] = img
        return Image(uiImage: img)
    }

    @MainActor private static var cache: [String: UIImage] = [:]
}

/// Icons for start (triangle), control (circle), finish (double circle) in course purple.
/// Course icon: the orienteering control flag (a square split diagonally, lower-right half filled — orange/white in
/// the field, drawn in the course purple here). Top-bar Course button and Course Planner header.
struct ControlFlagIcon: View {
    var color = Color(hexString: "#A626FF")
    var lineWidth: CGFloat = 1.6

    var body: some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height) - lineWidth
            let o = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
            let box = CGRect(origin: o, size: CGSize(width: side, height: side))
            var half = Path()
            half.move(to: CGPoint(x: box.maxX, y: box.minY))
            half.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
            half.addLine(to: CGPoint(x: box.minX, y: box.maxY))
            half.closeSubpath()
            ctx.fill(half, with: .color(color))
            ctx.stroke(Path(roundedRect: box, cornerRadius: 1.5), with: .color(color), lineWidth: lineWidth)
        }
        .accessibilityHidden(true)
    }
}

struct ControlGlyph: View {
    let kind: ControlKind
    var color = Color(hexString: "#A626FF")
    /// Start triangle pointing right, as in column A of the IOF description sheet (default: pointing up).
    var startPointsRight = false
    var body: some View {
        let purple = color
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2 - 1.5
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            switch kind {
            case .control:
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(purple), lineWidth: 1.6)
            case .finish:
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(purple), lineWidth: 1.4)
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r * 0.6, y: c.y - r * 0.6, width: 1.2 * r, height: 1.2 * r)), with: .color(purple), lineWidth: 1.4)
            case .start:
                var p = Path()
                for i in 0..<3 {
                    let a = (startPointsRight ? 0 : -Double.pi / 2) + Double(i) * 2 * .pi / 3
                    let q = CGPoint(x: c.x + r * cos(a) + (startPointsRight ? -r * 0.15 : 0), y: c.y + r * sin(a) + (startPointsRight ? 0 : r * 0.15))
                    if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
                }
                p.closeSubpath()
                ctx.stroke(p, with: .color(purple), lineWidth: 1.6)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Control editor (code + IOF description)

private struct ControlEditor: View {
    @ObservedObject var model: WorkspaceModel
    let controlID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var codeText = ""
    @State private var dimension = ""
    @State private var confirmDelete = false

    private var control: ControlPoint? { model.courseSet.control(controlID) }

    var body: some View {
        VStack(spacing: 0) {
            if let c = control {
                header(c)
                Divider().overlay(CP.line)
                ScrollView {
                    VStack(alignment: .leading, spacing: CP.Space.l) {
                        if c.kind == .control { codeCard(c) }
                        sizeCard(c)
                        descriptionCard(c)
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Delete from map and all courses", systemImage: "trash")
                                .font(.system(size: CP.fs(13), weight: .medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(CP.rose.strong)
                        .padding(.top, CP.Space.xs)
                        .accessibilityIdentifier("controlDelete")
                    }
                    .padding(CP.Space.xl)
                }
            }
        }
        .background(CP.paper)
        .frame(minWidth: CP.isMac ? 640 : nil, idealWidth: CP.isMac ? 680 : nil, minHeight: CP.isMac ? 620 : nil)
        .modifier(PageSizedSheet())
        .confirmationDialog("Delete this control from the map and all courses?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                model.deleteControl(controlID)
                dismiss()
            }
        }
        .onAppear {
            codeText = control?.code.map(String.init) ?? ""
            let d = control?.description.dimension
            dimension = IOFSymbols.symbol(d)?.column == .f ? "" : (d ?? "")
        }
    }

    // MARK: Parts

    private func header(_ c: ControlPoint) -> some View {
        let using = model.courseSet.courses.filter { $0.controlIDs.contains(c.id) }.map(\.name)
        return HStack(spacing: CP.Space.m) {
            ControlGlyph(kind: c.kind).frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: CP.Space.s) {
                    Text(c.kind.label).font(.system(size: CP.fs(17), weight: .semibold)).foregroundStyle(CP.ink)
                    Text(verbatim: c.label(in: model.courseSet)).font(CP.mono(17, weight: .semibold)).foregroundStyle(Color(hexString: "#A626FF"))
                }
                Text(using.isEmpty ? "Not used by any course yet." : "Used by: \(using.joined(separator: ", "))")
                    .font(.system(size: CP.fs(12))).foregroundStyle(CP.inkMuted)
                    .lineLimit(2)
            }
            Spacer(minLength: CP.Space.m)
            Button("Done") { finish() }
                .buttonStyle(PrimaryButtonStyle(compact: true))
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("controlEditorDone")
        }
        .padding(.horizontal, CP.Space.xl)
        .padding(.vertical, CP.Space.l)
    }

    private func codeCard(_ c: ControlPoint) -> some View {
        card("Code") {
            HStack(spacing: CP.Space.s) {
                Text("Control code").font(.system(size: CP.fs(14))).foregroundStyle(CP.ink)
                Spacer()
                TextField("31–255", text: $codeText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(CP.mono(15))
                    .padding(.horizontal, CP.Space.s)
                    .frame(width: 90, height: CP.isMac ? 28 : 36)
                    .background(CP.paper, in: RoundedRectangle(cornerRadius: CP.Radius.control))
                    .overlay(RoundedRectangle(cornerRadius: CP.Radius.control).strokeBorder(CP.line))
                    .onSubmit { applyCode() }
                    .accessibilityIdentifier("controlCode")
                Button("Use") { applyCode() }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                    .disabled(Int(codeText) == nil || Int(codeText) == c.code)
            }
        }
    }

    private func sizeCard(_ c: ControlPoint) -> some View {
        let pct = Int((c.effectiveSize * 100).rounded())
        return card("Size", footer: "100% = IOF standard size for this scale. All controls at once: Controls tab → Course symbol size.") {
            HStack(spacing: CP.Space.s) {
                Text("Object size").font(.system(size: CP.fs(14))).foregroundStyle(CP.ink)
                Spacer()
                if c.sizeFactor != nil {
                    Button { model.setControlSize(1, for: controlID) } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(CP.inkMuted)
                    .help("Back to the IOF standard (100%)")
                    .accessibilityLabel("IOF standard (100%)")
                }
                HStack(spacing: 0) {
                    stepButton("minus", label: "Smaller", enabled: c.effectiveSize > ControlPoint.sizeRange.lowerBound + 0.001) {
                        model.setControlSize(max(ControlPoint.sizeRange.lowerBound, c.effectiveSize - 0.1), for: controlID)
                    }
                    Text(verbatim: "\(pct)%").font(CP.mono(14, weight: .medium)).frame(width: 56)
                    stepButton("plus", label: "Larger", enabled: c.effectiveSize < ControlPoint.sizeRange.upperBound - 0.001) {
                        model.setControlSize(min(ControlPoint.sizeRange.upperBound, c.effectiveSize + 0.1), for: controlID)
                    }
                }
                .background(CP.paper, in: RoundedRectangle(cornerRadius: CP.Radius.control))
                .overlay(RoundedRectangle(cornerRadius: CP.Radius.control).strokeBorder(CP.line))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Control object size, \(pct) percent")
            }
        }
    }

    private func stepButton(_ icon: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: CP.fs(12), weight: .semibold))
                .frame(width: CP.isMac ? 30 : 40, height: CP.isMac ? 28 : 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? CP.ink : CP.inkMuted.opacity(0.5))
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func descriptionCard(_ c: ControlPoint) -> some View {
        card("Description (IOF)") {
            VStack(alignment: .leading, spacing: CP.Space.m) {
                Text(c.description.isEmpty ? "No description yet — choose the columns below." : c.description.text)
                    .font(.system(size: CP.fs(15), weight: .medium))
                    .foregroundStyle(c.description.isEmpty ? CP.inkMuted : CP.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(CP.Space.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(CP.paper, in: RoundedRectangle(cornerRadius: CP.Radius.control))
                    .overlay(RoundedRectangle(cornerRadius: CP.Radius.control).strokeBorder(CP.line))
                VStack(spacing: 0) {
                    // Columns in sheet order C → H.
                    columnRow(.c, value: c.description.which) { v in model.updateControl(controlID) { $0.description.which = v } }
                    rowDivider
                    columnRow(.d, value: c.description.feature) { v in model.updateControl(controlID) { $0.description.feature = v } }
                    rowDivider
                    // Second feature (column D symbols) only with Between, Crossing or Junction, as IOF 2024 asks.
                    columnRow(.e, value: c.description.appearance, secondFeatures: c.description.allowsSecondFeature) { v in
                        model.updateControl(controlID) { $0.description.appearance = v }
                    }
                    if !c.description.secondFeatureFollowsIOF {
                        // Left over after G / F changed: IOF 2024 needs Between, Crossing or Junction for it.
                        Label("A second feature in column E needs Between (12.14) in G, or Crossing (10.1) / Junction (10.2) in F (IOF 2024). Choose one of them or clear column E.",
                              systemImage: "exclamationmark.triangle")
                            .font(.system(size: CP.fs(12)))
                            .foregroundStyle(CP.butter.strong)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 30)
                            .padding(.bottom, CP.Space.s)
                            .accessibilityIdentifier("secondFeatureHint")
                    }
                    rowDivider
                    HStack(spacing: CP.Space.s) {
                        columnTitle("F", "Dimensions")
                        Spacer()
                        TextField("e.g. 1.5 or 8x4", text: $dimension)
                            .font(.system(size: CP.fs(13)))
                            .padding(.horizontal, CP.Space.s)
                            .frame(width: Self.fieldWidth, height: CP.isMac ? 28 : 34)
                            .background(CP.paper, in: RoundedRectangle(cornerRadius: CP.Radius.control))
                            .overlay(RoundedRectangle(cornerRadius: CP.Radius.control).strokeBorder(CP.line))
                            .onSubmit { saveDimension() }
                    }
                    .padding(.vertical, CP.Space.s)
                    rowDivider
                    columnRow(.f, value: IOFSymbols.symbol(c.description.dimension)?.column == .f ? c.description.dimension : nil,
                              title: "Combination / bend") { v in
                        dimension = ""
                        model.updateControl(controlID) { $0.description.dimension = v }
                    }
                    rowDivider
                    columnRow(.g, value: c.description.location) { v in
                        // A directional symbol keeps the chosen direction (north for a new choice).
                        let dir = c.description.location.flatMap { IOFSymbols.splitDirection($0).direction } ?? IOFSymbols.defaultDirection
                        model.updateControl(controlID) { $0.description.location = v.map { IOFSymbols.isDirectional($0) ? $0 + dir : $0 } }
                    }
                    if let g = c.description.location, case let (base, dir?) = IOFSymbols.splitDirection(g), IOFSymbols.isDirectional(base) {
                        directionRow(base: base, selected: dir)
                    }
                    rowDivider
                    columnRow(.h, value: c.description.other) { v in model.updateControl(controlID) { $0.description.other = v } }
                }
            }
        }
    }

    private var rowDivider: some View { Divider().overlay(CP.line) }

    /// Width of the column menus and the dimensions field, so they line up.
    private static let fieldWidth: CGFloat = 200

    private func columnTitle(_ column: String, _ title: String) -> some View {
        HStack(spacing: CP.Space.s) {
            Text(column)
                .font(CP.mono(12, weight: .semibold))
                .foregroundStyle(Color(hexString: "#A626FF"))
                .frame(width: 22, height: 22)
                .background(Color(hexString: "#A626FF").opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
            Text(title).font(.system(size: CP.fs(14))).foregroundStyle(CP.ink)
        }
    }

    /// Column G direction (12.1–12.7, 12.12): eight buttons with the rotated pictogram.
    private func directionRow(base: String, selected: String) -> some View {
        HStack(spacing: CP.Space.s) {
            Text("Direction").font(.system(size: CP.fs(13))).foregroundStyle(CP.inkMuted).padding(.leading, 30)
            Spacer(minLength: CP.Space.s)
            HStack(spacing: 2) {
                ForEach(IOFSymbols.directions, id: \.self) { dir in
                    let on = dir == selected
                    Button { model.updateControl(controlID) { $0.description.location = base + dir } } label: {
                        VStack(spacing: 1) {
                            (IOFSymbolView.image(base + dir) ?? Image(systemName: "questionmark"))
                                .resizable().scaledToFit().frame(width: 20, height: 20)
                            Text(dir).font(CP.mono(9, weight: on ? .semibold : .regular))
                        }
                        .foregroundStyle(on ? Color(hexString: "#A626FF") : CP.ink)
                        .frame(width: 30, height: 36)
                        .background(on ? Color(hexString: "#A626FF").opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Direction \(IOFSymbols.directionName(dir))")
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("direction-\(dir)")
                    .help(IOFSymbols.name(base + dir) ?? dir)
                }
            }
        }
        .padding(.bottom, CP.Space.s)
    }

    /// One IOF column: title on the left, the chosen symbol (menu) on the right. Column D is grouped as in the IOF spec.
    /// Legacy (2018) values still show; column G shows the chosen direction.
    /// `secondFeatures`: column E also lists every column D symbol as a second feature (between, crossing, junction).
    private func columnRow(_ column: IOFSymbol.Column, value: String?, title: String? = nil, secondFeatures: Bool = false,
                           set: @escaping (String?) -> Void) -> some View {
        // Indoor maps (ISInOM) list the indoor features (pillar, toilet, table …) first; other maps last.
        let indoor = model.project.sheet.isIndoor
        let own = IOFSymbols.pickerSymbols(in: column, indoor: indoor)
        let extra = secondFeatures ? IOFSymbols.pickerSymbols(in: .d, indoor: indoor).map { sym -> IOFSymbol in
            var s = sym
            s.group = "Second feature · " + (sym.group ?? "Features")
            return s
        } : []
        // With the second features below, the column's own symbols get a header too.
        let symbols = (secondFeatures ? own.map { sym -> IOFSymbol in
            var s = sym
            s.group = s.group ?? column.title
            return s
        } : own) + extra
        let groups = Array(NSOrderedSet(array: symbols.map { $0.group ?? "" })) as? [String] ?? [""]
        let name = title ?? column.title
        let pickedID = value.map { column == .g ? IOFSymbols.splitDirection($0).base : $0 }
        let chosen = value.flatMap { id in IOFSymbols.symbol(id) ?? symbols.first { $0.id == id } }
        return HStack(spacing: CP.Space.s) {
            columnTitle(column.rawValue, name)
            Spacer(minLength: CP.Space.m)
            SolidMenu(items: [.action("—", checked: value == nil) { set(nil) }] + groups.flatMap { g in
                symbols.filter { ($0.group ?? "") == g }.map { sym in
                    MenuItem.action("\(sym.id)  \(sym.name)",
                                    image: IOFSymbolView.image(sym.id) ?? Image(systemName: "questionmark.square.dashed"),
                                    checked: sym.id == pickedID, section: g.isEmpty ? nil : g) { set(sym.id) }
                }
            }, width: 320, gridKey: "controlDescriptionSymbols") {
                HStack(spacing: 6) {
                    if let chosen, let img = IOFSymbolView.image(chosen.id) {
                        img.resizable().scaledToFit().frame(width: 18, height: 18)
                    }
                    Text(chosen.map { $0.isLegacy ? "\($0.name) (2018)" : "\(pickedID ?? $0.id)  \($0.name)" } ?? "Choose…")
                        .font(.system(size: CP.fs(13)))
                        .foregroundStyle(chosen == nil ? CP.inkMuted : CP.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: CP.fs(10))).foregroundStyle(CP.inkMuted)
                }
                .padding(.horizontal, CP.Space.s)
                .frame(width: Self.fieldWidth)
                .frame(height: CP.isMac ? 28 : 34)
                .background(CP.paper, in: RoundedRectangle(cornerRadius: CP.Radius.control))
                .overlay(RoundedRectangle(cornerRadius: CP.Radius.control).strokeBorder(CP.line))
                .contentShape(Rectangle())
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel("\(column.rawValue) · \(name)")
            .accessibilityValue(chosen.map { "\(pickedID ?? $0.id) \($0.name)" } ?? "none")
        }
        .padding(.vertical, CP.Space.s)
    }

    private func card<Content: View>(_ title: String, footer: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: CP.Space.s) {
            Text(title.uppercased())
                .font(.system(size: CP.fs(11), weight: .semibold)).tracking(0.6)
                .foregroundStyle(CP.inkMuted)
            content()
                .padding(CP.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(CP.paper2, in: RoundedRectangle(cornerRadius: CP.Radius.panel, style: .continuous))
            if let footer {
                Text(footer).font(.system(size: CP.fs(12))).foregroundStyle(CP.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Actions

    private func saveDimension() {
        guard let c = control, IOFSymbols.symbol(c.description.dimension)?.column != .f, dimension != (c.description.dimension ?? "") else { return }
        model.updateControl(controlID) { $0.description.dimension = dimension.isEmpty ? nil : dimension }
    }

    private func finish() {
        saveDimension()
        applyCode()
        dismiss()
    }

    private func applyCode() {
        guard let c = control, c.kind == .control, let code = Int(codeText), code != c.code else { return }
        model.setCode(code, for: controlID)
        codeText = model.courseSet.control(controlID)?.code.map(String.init) ?? codeText
    }
}

/// iPad: a wider (page-sized) sheet where available; Mac: the frame of the content decides.
struct PageSizedSheet: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, macCatalyst 18.0, *) {
            content.presentationSizing(.page)
        } else {
            content
        }
    }
}

/// Large preview sheet: Mac ≈ 92% of the window; iPad the page-sized sheet (iOS 18+).
struct LargePreviewSheet: ViewModifier {
    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        let size = Self.windowSize
        let sized = content.frame(minWidth: max(720, size.width * 0.92), minHeight: max(560, size.height * 0.92))
        if #available(macCatalyst 18.0, *) { sized.presentationSizing(.fitted) } else { sized }
        #else
        if #available(iOS 18.0, *) { content.presentationSizing(.page) } else { content }
        #endif
    }

    /// Size of the key window (points); falls back to a laptop-sized window.
    static var windowSize: CGSize {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow }
        return window?.bounds.size ?? CGSize(width: 1280, height: 800)
    }
}

// MARK: - Selected control size (status bar)

/// − 100% + for the selected control; tap the percentage = back to the IOF standard.
private struct ControlSizeStepper: View {
    @ObservedObject var model: WorkspaceModel
    let control: ControlPoint

    var body: some View {
        HStack(spacing: CP.Space.xs) {
            ControlGlyph(kind: control.kind).frame(width: 16, height: 16)
            Text(verbatim: control.label(in: model.courseSet)).font(CP.mono(12, weight: .semibold))
            Button { model.stepControlSize(-0.1, for: control.id) } label: { Image(systemName: "minus") }
                .buttonStyle(PastelButtonStyle())
                .disabled(control.effectiveSize <= ControlPoint.sizeRange.lowerBound + 0.001)
                .accessibilityLabel("Shrink control")
                .help("Shrink control")
            Button { model.setControlSize(1, for: control.id) } label: {
                Text(verbatim: "\(Int((control.effectiveSize * 100).rounded()))%").font(CP.mono(12)).frame(minWidth: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Control size \(Int((control.effectiveSize * 100).rounded())) percent, tap for IOF standard")
            .help("Control size \(Int((control.effectiveSize * 100).rounded())) percent, tap for IOF standard")
            Button { model.stepControlSize(0.1, for: control.id) } label: { Image(systemName: "plus") }
                .buttonStyle(PastelButtonStyle())
                .disabled(control.effectiveSize >= ControlPoint.sizeRange.upperBound - 0.001)
                .accessibilityLabel("Enlarge control")
                .help("Enlarge control")
        }
        .tint(CP.ink)
    }
}

// MARK: - PDF preview (same as the export)

struct CoursePreviewSheet: View {
    @ObservedObject var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var courseID: UUID?
    @State private var page = 0
    @State private var data: Data?
    @State private var share: ExportSheet.ShareItems?

    private var hasSeparatePage: Bool {
        let l = model.courseSet.effectivePrintLayout
        return l.separateDescriptionPage || !l.descriptionOnMap
    }

    /// The "All controls" option in the course menu.
    private static let allControlsID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// nil = "All controls" (master).
    private var course: Course? {
        let id = courseID ?? model.selectedCourseID
        return id == Self.allControlsID ? nil : id.flatMap { model.courseSet.course($0) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: CP.Space.m) {
                HStack(spacing: CP.Space.m) {
                    Picker("Course", selection: Binding(get: { course?.id ?? Self.allControlsID }, set: { courseID = $0 })) {
                        Text("All controls").tag(Self.allControlsID)
                        ForEach(model.courseSet.courses) { Text($0.name).tag($0.id) }
                    }
                    .pickerStyle(.menu)
                    if hasSeparatePage {
                        Segmented("Page", selection: $page, [.init(0, "Competition map"), .init(1, "Separate descriptions")])
                        .frame(maxWidth: 360)
                    }
                }
                .padding(.horizontal, CP.Space.l)
                if let data {
                    PDFPreview(data: data, page: page)
                        .accessibilityLabel(page == 1 ? "Preview control description page" : "Preview competition map")
                } else {
                    ProgressView("Preparing PDF…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Text("Exactly what the exported PDF contains: \(model.project.sheet.paper.name) map at 1:\(model.project.sheet.scaleDenominator) with overprint, control descriptions, and course text, shapes, and images\(hasSeparatePage ? ", plus a separate description page" : ""). Pinch to zoom.")
                    .font(.system(size: CP.fs(12))).foregroundStyle(CP.inkMuted)
                    .padding(.horizontal, CP.Space.l)
                    .padding(.bottom, CP.Space.s)
            }
            .padding(.top, CP.Space.s)
            .background(CP.paper2)
            .navigationTitle("Preview \(course?.name ?? "All controls")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { Button("Close") { dismiss() } }.buttonStyle(SecondaryButtonStyle(compact: true)) }.plainBar()
                ToolbarItem(placement: .sheetConfirm) { Group {
                    Button("Export PDF") { exportPDF() }.disabled(data == nil)
                }.buttonStyle(PrimaryButtonStyle(compact: true)) }.plainBar()
            }
            .task(id: course?.id ?? Self.allControlsID) { await render() }
            .sheet(item: $share) { ActivityView(items: $0.urls) }
        }
    }

    private func render() async {
        data = nil
        guard let req = model.coursePDFRequest(for: course) else { return }
        data = await Task.detached(priority: .userInitiated) { GeoPDFExporter.document(req) }.value
    }

    private func exportPDF() {
        guard let data else { return }
        let dir = TempExports.newDirectory()
        let url = dir.appendingPathComponent("\(safeFileName(model.project.name))_\(safeFileName(course?.name ?? "All controls")).pdf")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: url)
            share = ExportSheet.ShareItems(urls: [url])
        } catch {
            model.notice = "Couldn't write PDF: \(error.localizedDescription)"
        }
    }
}

/// PDFKit: shows one page (pinch to zoom).
private struct PDFPreview: UIViewRepresentable {
    let data: Data
    let page: Int

    final class Coordinator {
        var data: Data?
        var page = -1
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePage  // one whole page visible, like a printed sheet
        v.displayDirection = .vertical
        v.backgroundColor = UIColor(white: 0.9, alpha: 1)
        v.pageShadowsEnabled = true
        return v
    }

    func updateUIView(_ v: PDFView, context: Context) {
        if context.coordinator.data != data {
            context.coordinator.data = data
            v.document = PDFDocument(data: data)
        }
        guard let doc = v.document, let p = doc.page(at: min(page, doc.pageCount - 1)), context.coordinator.page != page || v.currentPage != p else { return }
        context.coordinator.page = page
        DispatchQueue.main.async {
            if page == 1 {
                // Description page: zoom in on the table (top-left of the A4) so it's readable; pinch to zoom again.
                v.autoScales = false
                let box = p.bounds(for: .mediaBox)
                v.scaleFactor = max(v.bounds.width, 300) / 260
                v.go(to: CGRect(x: 0, y: box.height - 300, width: 260, height: 300), on: p)
            } else {
                v.autoScales = true
                v.go(to: p)
            }
        }
    }
}

// MARK: - Course description sheet (IOF 2024 rows)

/// Per-course sheet settings: classes line, 14.1 distance to the start triangle, 15.x special instructions between
/// controls, and the 16.x route to the finish.
private struct DescriptionCourseSection: View {
    @ObservedObject var model: WorkspaceModel
    let course: Course
    @State private var classes = ""

    private var current: Course { model.courseSet.course(course.id) ?? course }
    private var controlCount: Int { model.courseSet.controls(of: current).filter { $0.kind == .control }.count }

    var body: some View {
        let c = current
        VStack(alignment: .leading, spacing: CP.Space.s) {
            Text("Course sheet").font(.system(size: CP.fs(15), weight: .semibold)).foregroundStyle(CP.ink)
            HStack(spacing: CP.Space.s) {
                Text("Classes")
                Spacer(minLength: CP.Space.m)
                TextField("e.g. M45 M50 W21", text: $classes)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                    .onSubmit(commitClasses)
                    .onDisappear(perform: commitClasses)
                    .accessibilityIdentifier("courseClasses")
            }
            Stepper(value: Binding(get: { c.startDistanceM ?? 0 },
                                   set: { v in model.updateCourse(course.id) { $0.startDistanceM = v > 0 ? v : nil } }),
                    in: 0...5000, step: 10) {
                HStack {
                    Text("Distance to start triangle")
                    Spacer()
                    Text(verbatim: c.startDistanceM.map { "\($0) m" } ?? "Off").font(CP.mono(13))
                        .foregroundStyle(c.startDistanceM == nil ? CP.inkMuted : CP.ink)
                }
            }
            .accessibilityIdentifier("startDistance")
            VStack(alignment: .leading, spacing: CP.Space.xs) {
                Text("Route to finish").font(.system(size: CP.fs(13))).foregroundStyle(CP.inkMuted)
                Segmented("Route to finish", selection: Binding(get: { c.effectiveFinishRoute },
                                                                set: { v in model.updateCourse(course.id) { $0.finishRoute = v == .navigate ? nil : v } }),
                          [.init(FinishRoute.taped, "Taped"), .init(FinishRoute.funnel, "Funnel"), .init(FinishRoute.navigate, "Navigate")])
                .accessibilityIdentifier("finishRoute")
                Text("\(c.effectiveFinishRoute.rawValue) \(c.effectiveFinishRoute.label)")
                    .font(.system(size: CP.fs(12))).foregroundStyle(CP.inkMuted)
            }
            Divider().overlay(CP.line)
            HStack {
                Text("Special instructions").font(.system(size: CP.fs(14), weight: .medium)).foregroundStyle(CP.ink)
                Spacer()
                SolidMenu(items: SpecialInstruction.Kind.allCases.map { kind in
                    .action("\(kind.rawValue)  \(kind.label)", identifier: "addSpecial-\(kind.rawValue)") { add(kind) }
                }, width: 320) {
                    Label("Add", systemImage: "plus.circle.fill")
                        .font(.system(size: CP.fs(13), weight: .semibold))
                        .foregroundStyle(Color(hexString: "#A626FF"))
                }
                .accessibilityLabel("Add special instruction")
                .accessibilityIdentifier("addSpecialInstruction")
            }
            let list = c.allSpecialInstructions
            if list.isEmpty {
                Text("Taped routes, mandatory crossings, map exchange or map flip, shown as rows between the controls.")
                    .font(.system(size: CP.fs(12))).foregroundStyle(CP.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
                if i > 0 { Divider().overlay(CP.line) }
                specialRow(item, index: i, count: list.count)
            }
        }
        .onAppear { classes = current.classes ?? "" }
    }

    private func specialRow(_ item: SpecialInstruction, index i: Int, count: Int) -> some View {
        let meters = item.kind.hasLength ? item.lengthM : nil
        let row = DescriptionSheet.Row.special(.instruction(item.kind, meters: meters))
        return VStack(alignment: .leading, spacing: CP.Space.xs) {
            HStack(spacing: CP.Space.s) {
                if let shapes = IOFPictogram.rowShapes(row) {
                    IOFSymbolView(shapes: shapes, color: CP.ink, unitsWide: IOFPictogram.rowUnits)
                        .frame(width: 128, height: 16)
                        .overlay(Rectangle().strokeBorder(CP.line))
                }
                Text("\(item.kind.rawValue)  \(item.kind.label)").font(.system(size: CP.fs(13))).foregroundStyle(CP.ink).lineLimit(1)
                Spacer(minLength: 4)
                Button { move(i, by: -1) } label: { Image(systemName: "arrow.up") }
                    .disabled(i == 0)
                    .accessibilityLabel("Move up \(item.kind.label)")
                    .help("Move up")
                Button { move(i, by: 1) } label: { Image(systemName: "arrow.down") }
                    .disabled(i == count - 1)
                    .accessibilityLabel("Move down \(item.kind.label)")
                    .help("Move down")
                Button(role: .destructive) { remove(item.id) } label: { Image(systemName: "minus.circle.fill") }
                    .accessibilityLabel("Remove \(item.kind.label)")
                    .help("Remove")
            }
            .buttonStyle(.borderless)
            Stepper(value: Binding(get: { min(item.afterControl, controlCount) },
                                   set: { v in update(item.id) { $0.afterControl = v } }),
                    in: 0...max(controlCount, 0)) {
                HStack {
                    Text("Position")
                    Spacer()
                    Text(verbatim: item.afterControl <= 0 ? "After start" : "After control \(min(item.afterControl, controlCount))")
                        .font(CP.mono(13))
                }
            }
            .accessibilityIdentifier("specialPosition-\(i)")
            if item.kind.hasLength {
                Stepper(value: Binding(get: { item.lengthM ?? 0 }, set: { v in update(item.id) { $0.lengthM = v > 0 ? v : nil } }),
                        in: 0...5000, step: 10) {
                    HStack {
                        Text("Length")
                        Spacer()
                        Text(verbatim: item.lengthM.map { "\($0) m" } ?? "–").font(CP.mono(13))
                    }
                }
                .accessibilityIdentifier("specialLength-\(i)")
            }
        }
        .padding(.vertical, CP.Space.xs)
    }

    // MARK: Actions

    private func commitClasses() {
        let t = classes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t != (current.classes ?? "") else { return }
        model.updateCourse(course.id) { $0.classes = t.isEmpty ? nil : t }
    }

    /// New instruction after the selected control of this course, otherwise after the last control.
    private func add(_ kind: SpecialInstruction.Kind) {
        let seq = model.selectedControlID.flatMap { model.courseSet.sequenceNumbers(of: current)[$0] } ?? controlCount
        model.updateCourse(course.id) { c in
            c.specialInstructions = c.allSpecialInstructions
                + [SpecialInstruction(kind: kind, afterControl: seq, lengthM: kind.hasLength ? 50 : nil)]
        }
    }

    private func update(_ id: UUID, _ change: @escaping (inout SpecialInstruction) -> Void) {
        model.updateCourse(course.id) { c in
            var list = c.allSpecialInstructions
            guard let i = list.firstIndex(where: { $0.id == id }) else { return }
            change(&list[i])
            c.specialInstructions = list
        }
    }

    private func move(_ i: Int, by d: Int) {
        model.updateCourse(course.id) { c in
            var list = c.allSpecialInstructions
            let j = i + d
            guard list.indices.contains(i), list.indices.contains(j) else { return }
            list.swapAt(i, j)
            c.specialInstructions = list
        }
    }

    private func remove(_ id: UUID) {
        model.updateCourse(course.id) { c in
            let list = c.allSpecialInstructions.filter { $0.id != id }
            c.specialInstructions = list.isEmpty ? nil : list
        }
    }
}

// MARK: - Print layout

/// Left / center / right for each heading text of the description sheet (title, organizer, classes, course name).
private struct HeadingAlignmentRows: View {
    @ObservedObject var model: WorkspaceModel
    let layout: CoursePrintLayout

    var body: some View {
        let rows: [(String, String, WritableKeyPath<CoursePrintLayout, CoursePrintLayout.HeadingAlignment>)] = [
            ("Event title", "alignTitle", \.titleAlignment),
            ("Organizer", "alignOrganizer", \.organizerAlignment),
            ("Classes", "alignClasses", \.classesAlignment),
            ("Course name", "alignCourseName", \.courseNameAlignment),
        ]
        VStack(alignment: .leading, spacing: CP.Space.xs) {
            Text("Text alignment").font(.system(size: CP.fs(13))).foregroundStyle(CP.inkMuted)
            ForEach(rows, id: \.1) { title, id, key in
                HStack {
                    Text(title)
                    Spacer()
                    Segmented(title, selection: Binding(get: { layout[keyPath: key] }, set: { v in model.updatePrintLayout { $0[keyPath: key] = v } }),
                              CoursePrintLayout.HeadingAlignment.allCases.map {
                                  .init($0, $0.label, icon: $0 == .left ? "text.alignleft" : $0 == .center ? "text.aligncenter" : "text.alignright",
                                        iconOnly: true)
                              })
                    .frame(width: 150)
                    .accessibilityIdentifier(id)
                }
            }
        }
    }
}

/// One-page competition map settings: description position + size, title, north arrow, scale bar.
private struct PrintLayoutSection: View {
    @ObservedObject var model: WorkspaceModel
    let sheet: DescriptionSheet

    var body: some View {
        let l = model.courseSet.effectivePrintLayout
        VStack(alignment: .leading, spacing: CP.Space.s) {
            Text("Print layout").font(.system(size: CP.fs(15), weight: .semibold)).foregroundStyle(CP.ink)
            Toggle("Descriptions on map", isOn: Binding(get: { l.descriptionOnMap }, set: { v in model.updatePrintLayout { $0.descriptionOnMap = v } }))
            Segmented("Description style", selection: Binding(get: { l.descriptionSymbols }, set: { v in model.updatePrintLayout { $0.descriptionSymbols = v } }),
                      [.init(true, "IOF symbols"), .init(false, "Text")])
            .accessibilityIdentifier("descriptionStyle")
            Segmented("Description color", selection: Binding(get: { l.descriptionColor }, set: { v in model.updatePrintLayout { $0.descriptionColor = v } }),
                      CoursePrintLayout.DescriptionColor.allCases.map { .init($0, $0 == .black ? "Black" : "Purple (like controls)") })
            .accessibilityIdentifier("descriptionColor")
            HeadingAlignmentRows(model: model, layout: l)
            if l.descriptionOnMap {
                Stepper(value: Binding(get: { l.descriptionCellMM }, set: { v in model.updatePrintLayout { $0.descriptionCellMM = v } }),
                        in: CoursePrintLayout.cellRangeMM, step: 0.5) {
                    HStack {
                        Text("Description box size")
                        Spacer()
                        Text(verbatim: Fmt.mm(l.descriptionCellMM, decimals: 1)).font(CP.mono(13))
                    }
                }
                // Overflow rows move to the next column.
                Toggle("Limit rows per column", isOn: Binding(get: { l.descriptionMaxRows != nil },
                                                              set: { v in model.updatePrintLayout { $0.descriptionMaxRows = v ? 8 : nil } }))
                if let rows = l.descriptionMaxRows {
                    Stepper(value: Binding(get: { rows }, set: { v in model.updatePrintLayout { $0.descriptionMaxRows = v } }),
                            in: CoursePrintLayout.maxRowsRange) {
                        HStack {
                            Text("Max rows")
                            Spacer()
                            Text(verbatim: "\(rows) rows · \(sheet.columns(maxRows: rows).count) columns").font(CP.mono(13))
                        }
                    }
                    .accessibilityLabel("Max rows per column")
                    .accessibilityValue("\(rows)")
                }
                DescriptionPositionEditor(model: model, sheet: sheet, layout: l)
            }
            Toggle("Separate description page", isOn: Binding(get: { l.separateDescriptionPage || !l.descriptionOnMap },
                                                             set: { v in model.updatePrintLayout { $0.separateDescriptionPage = v } }))
                .disabled(!l.descriptionOnMap)
            Text("IOF 2024: description boxes 5–7 mm. Descriptions have a white background on the map.")
                .font(.system(size: CP.fs(11))).foregroundStyle(CP.inkMuted)
        }
        .font(.system(size: CP.fs(14)))
        .tint(CP.sage.strong)
    }
}

/// Border of a rectangle / ellipse (None, course line width, or a width in mm) or the width of a line.
private struct BorderWidthRow: View {
    @ObservedObject var model: WorkspaceModel
    let item: CourseItem
    let allowsNone: Bool

    /// nil = default (course line), then the presets (0 = none, shapes only).
    private var steps: [Double?] {
        [nil] + CourseItem.borderPresetsMM.filter { allowsNone || $0 > 0 }.map { Optional($0) }
    }

    private var index: Int {
        guard let w = item.borderWidthMM else { return 0 }
        return steps.indices.min { abs((steps[$0] ?? -9) - w) < abs((steps[$1] ?? -9) - w) } ?? 0
    }

    private var label: String {
        guard let w = item.borderWidthMM else {
            let mm = model.courseStyle.lineWidthMM * model.courseSet.effectiveAppearance.lineScale
            return "Default (\(Fmt.mm(mm, decimals: 2)))"
        }
        return w <= 0 ? "None" : Fmt.mm(w, decimals: 2)
    }

    var body: some View {
        Stepper(value: Binding(get: { index }, set: { i in
            let v = steps[min(max(i, 0), steps.count - 1)]
            model.updateCourseItem(item.id) { $0.borderWidthMM = v }
        }), in: 0...(steps.count - 1)) {
            HStack {
                Text(allowsNone ? "Border" : "Line width")
                Spacer()
                Text(verbatim: label).font(CP.mono(13)).foregroundStyle(item.borderWidthMM == nil ? CP.inkMuted : CP.ink)
            }
        }
        .accessibilityIdentifier("courseItemBorder")
        .accessibilityValue(label)
        if allowsNone, !item.hasBorder, !item.isFilled {
            Text("No border and no fill: the shape is invisible on the map.")
                .font(.system(size: CP.fs(11))).foregroundStyle(CP.inkMuted)
        }
    }
}

/// Description position: drag the purple box in the map area thumbnail, or pick a corner.
private struct DescriptionPositionEditor: View {
    @ObservedObject var model: WorkspaceModel
    let sheet: DescriptionSheet
    let layout: CoursePrintLayout
    @State private var drag: CGSize = .zero
    /// The course map as printed (without the description box), so the box can be placed clear of map detail.
    @State private var mapImage: UIImage?

    /// Changes when the printed map would change (map objects, controls, courses, objects), not when the box moves.
    private var renderKey: Int {
        var h = Hasher()
        h.combine(model.selectedCourseID)
        h.combine(model.courseSet.controls)
        h.combine(model.courseSet.courses)
        h.combine(model.courseSet.items)
        h.combine(model.courseSet.appearance)
        h.combine(model.features.count)
        h.combine(model.project.sheet.scaleDenominator)
        return h.finalize()
    }

    private func renderMap(widthPx: CGFloat) async {
        guard var req = model.coursePDFRequest(for: model.selectedCourse) else { mapImage = nil; return }
        req.descriptions = nil
        req.watermark = nil
        let sheet = model.project.sheet
        let data = await Task.detached(priority: .utility) { GeoPDFExporter.document(req) }.value
        guard !Task.isCancelled else { return }
        mapImage = Self.mapArea(of: data, sheet: sheet, widthPx: widthPx)
    }

    /// Page 1 of the course PDF, cropped to the map area (the thumbnail's coordinate space).
    static func mapArea(of data: Data, sheet: SheetSpec, widthPx: CGFloat) -> UIImage? {
        guard let page = PDFDocument(data: data)?.page(at: 0) else { return nil }
        let box = GeoPDFExporter.layout(sheet).map
        let mapW = box.x1 - box.x0, mapH = box.y1 - box.y0
        guard mapW > 0, mapH > 0 else { return nil }
        let scale = widthPx / mapW
        let size = CGSize(width: widthPx, height: mapH * scale)
        let media = page.bounds(for: .mediaBox)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let cg = ctx.cgContext
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: scale, y: -scale)
            cg.translateBy(x: -box.x0 - media.minX, y: -box.y0 - media.minY)
            page.draw(with: .mediaBox, to: cg)
        }
    }

    var body: some View {
        let spec = model.project.sheet
        let block = GeoPDFExporter.descriptionBlockSizeMM(sheet, layout: layout)
        let origin = GeoPDFExporter.descriptionOriginMM(block: block, layout: layout, sheet: spec)
        let width: CGFloat = 340
        let k = width / spec.mappingWidthMM
        let height = spec.mappingHeightMM * k
        let columns = sheet.columns(maxRows: layout.descriptionMaxRows).count
        VStack(alignment: .leading, spacing: CP.Space.s) {
            HStack {
                Text("Description position")
                Spacer()
                Text(layout.descriptionOffsetMM == nil ? layout.descriptionCorner.label
                     : "\(Int(origin.x.rounded())) × \(Int(origin.y.rounded())) mm")
                    .font(CP.mono(12)).foregroundStyle(CP.inkMuted)
                    .accessibilityIdentifier("descriptionPosition")
            }
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.white)
                if let mapImage {
                    Image(uiImage: mapImage).resizable().frame(width: width, height: height)
                        .accessibilityHidden(true)
                } else {
                    ProgressView().frame(width: width, height: height)
                }
                Rectangle().strokeBorder(CP.line).frame(width: width, height: height)
                // One box per column with the free gap between them, as printed. White like the printed descriptions,
                // see-through so the map under it stays visible while placing.
                HStack(alignment: .top, spacing: GeoPDFExporter.descriptionColumnGap(GeoPDFExporter.clampedCellMM(layout)) * k) {
                    ForEach(0..<columns, id: \.self) { _ in
                        ZStack {
                            Rectangle().fill(Color.white.opacity(0.55))
                            Rectangle().fill(Color(hexString: "#A626FF").opacity(0.18))
                            Rectangle().strokeBorder(Color(hexString: "#A626FF"), lineWidth: 1.5)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .contentShape(Rectangle())
                .frame(width: block.w * k, height: block.h * k)
                .offset(x: origin.x * k + drag.width, y: origin.y * k + drag.height)
                .gesture(DragGesture()
                    .onChanged { drag = $0.translation }
                    .onEnded { v in
                        let x = ((origin.x + v.translation.width / k)).rounded()
                        let y = ((origin.y + v.translation.height / k)).rounded()
                        drag = .zero
                        model.updatePrintLayout { $0.descriptionOffsetMM = Point2D(x: max(0, x), y: max(0, y)) }
                    })
                .accessibilityLabel("Description box, drag to move")
            }
            .frame(width: width, height: height)
            .clipped()
            .task(id: renderKey) { await renderMap(widthPx: width * 3) }
            HStack(spacing: CP.Space.xs) {
                ForEach(CoursePrintLayout.Corner.allCases, id: \.self) { c in
                    Button(c.label) {
                        model.updatePrintLayout { $0.descriptionCorner = c; $0.descriptionOffsetMM = nil }
                    }
                    .font(.system(size: CP.fs(12)))
                    .buttonStyle(PastelButtonStyle(tone: layout.descriptionOffsetMM == nil && layout.descriptionCorner == c ? CP.lavender : CP.sand))
                }
            }
            Text("Drag the purple box to place it freely, or pick a corner. The thumbnail shows the printed map area of this course.")
                .font(.system(size: CP.fs(11))).foregroundStyle(CP.inkMuted)
        }
    }
}

/// Editor for the selected course object: text content, size, fill, image width, courses, delete.
private struct CourseItemEditor: View {
    @ObservedObject var model: WorkspaceModel
    let item: CourseItem
    @State private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: CP.Space.s) {
            switch item.kind {
            case .text:
                // Text box: Return starts a new line (each line is printed centred under the previous one); saved when
                // the box loses focus, on Done, or when another object is picked.
                TextEditor(text: $text)
                    .font(.system(size: CP.fs(14)))
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .frame(minHeight: 96, maxHeight: 220)
                    .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(editing ? Color(hexString: "#A626FF").opacity(0.6) : CP.line))
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Text (e.g. place name, post number). Return = new line.")
                                .font(.system(size: CP.fs(14))).foregroundStyle(CP.inkMuted)
                                .padding(.horizontal, 9).padding(.vertical, 10)
                                .allowsHitTesting(false)
                        }
                    }
                    .focused($editing)
                    .onChange(of: editing) { _, now in if !now { commit() } }
                    .accessibilityIdentifier("courseItemText")
                let lines = text.split(separator: "\n", omittingEmptySubsequences: false).count
                if lines > 1 {
                    Text("\(lines) lines · \(item.effectiveTextAlignment.label.lowercased())-aligned, \(Fmt.number(item.effectiveLineSpacing, decimals: 2)) × letter height apart")
                        .font(.system(size: CP.fs(11))).foregroundStyle(CP.inkMuted)
                }
                HStack(spacing: CP.Space.s) {
                    Text("Alignment")
                    Spacer()
                    Segmented("Alignment", selection: Binding(get: { item.effectiveTextAlignment }, set: { v in
                        model.updateCourseItem(item.id) { $0.textAlignment = v == .center ? nil : v }
                    }), CoursePrintLayout.HeadingAlignment.allCases.map {
                        .init($0, $0.label, icon: $0 == .left ? "text.alignleft" : $0 == .center ? "text.aligncenter" : "text.alignright",
                              iconOnly: true)
                    })
                    .frame(width: 150)
                    .accessibilityIdentifier("courseTextAlignment")
                }
                Stepper(value: Binding(get: { item.effectiveLineSpacing }, set: { v in
                    model.updateCourseItem(item.id) {
                        let r = (v * 100).rounded() / 100
                        $0.lineSpacing = abs(r - CourseItem.defaultLineSpacing) < 0.001 ? nil : r
                    }
                }), in: CourseItem.lineSpacingRange, step: 0.05) {
                    HStack {
                        Text("Line height")
                        Spacer()
                        Text(verbatim: "\(Fmt.number(item.effectiveLineSpacing, decimals: 2)) ×")
                            .font(CP.mono(13))
                    }
                }
                .accessibilityLabel("Line height")
                .accessibilityValue("\(Fmt.number(item.effectiveLineSpacing, decimals: 2)) times the letter height")
                .accessibilityIdentifier("courseTextLineHeight")
                .help("Distance between lines as a multiple of the letter height (default 1.25 ×)")
                Stepper(value: Binding(get: { item.effectiveTextHeightMM },
                                       set: { v in model.updateCourseItem(item.id) { $0.textHeightMM = v } }),
                        in: CourseItem.textHeightRangeMM, step: 0.5) {
                    HStack {
                        Text("Font size")
                        Spacer()
                        Text(verbatim: "\(Fmt.mm(item.effectiveTextHeightMM, decimals: 1)) · \(Int(CourseItem.points(forTextHeightMM: item.effectiveTextHeightMM).rounded())) pt")
                            .font(CP.mono(13))
                    }
                }
                .accessibilityLabel("Font size")
                .accessibilityValue(Fmt.mm(item.effectiveTextHeightMM, decimals: 1))
                HStack(spacing: CP.Space.s) {
                    Text("Style")
                    Spacer()
                    Segmented("Weight", selection: Binding(get: { item.bold == true },
                                                           set: { v in model.updateCourseItem(item.id) { $0.bold = v ? true : nil } }),
                              [.init(false, "Normal"), .init(true, "Bold", bold: true)])
                    .frame(width: 150)
                    .accessibilityIdentifier("courseTextWeight")
                    Toggle(isOn: Binding(get: { item.italic == true },
                                         set: { v in model.updateCourseItem(item.id) { $0.italic = v ? true : nil } })) {
                        Image(systemName: "italic")
                    }
                    .toggleStyle(.button)
                    .accessibilityLabel("Italic")
                    .help("Italic")
                    .accessibilityIdentifier("courseTextItalic")
                }
            case .rectangle, .ellipse:
                // None / transparent (e.g. out-of-bounds area, map shows through) / solid (e.g. a cover or a panel).
                Segmented("Fill", selection: Binding(get: { !item.isFilled ? 0 : (item.isSolidFill ? 2 : 1) }, set: { v in
                    model.updateCourseItem(item.id) {
                        $0.filled = v == 0 ? nil : true
                        $0.fillOpacity = v == 2 ? 1 : nil
                    }
                }), [.init(0, "None"), .init(1, "Transparent"), .init(2, "Solid")])
                .accessibilityIdentifier("courseShapeFill")
                BorderWidthRow(model: model, item: item, allowsNone: true)
            case .image:
                Stepper(value: Binding(get: { item.widthMM ?? CourseItem.defaultImageWidthMM },
                                       set: { v in model.updateCourseItem(item.id) { $0.widthMM = v } }),
                        in: CourseItem.imageWidthRangeMM, step: 5) {
                    HStack { Text("Width on paper"); Spacer(); Text(verbatim: Fmt.mm(item.widthMM ?? CourseItem.defaultImageWidthMM, decimals: 0)).font(CP.mono(13)) }
                }
                .accessibilityIdentifier("courseImageWidth")
            case .line:
                BorderWidthRow(model: model, item: item, allowsNone: false)
            default:
                Text(item.kind.placement == .tap ? "IOF course symbol. Drag it to move." : "IOF course symbol, sized for the map scale (\(model.project.sheet.mapStandard.label)).")
                    .font(.system(size: CP.fs(12))).foregroundStyle(CP.inkMuted)
                if item.kind.isRotatable {
                    CourseSymbolRotationRow(model: model, item: item)
                }
            }
            // IOF course symbols stay IOF purple (course overprint standard); layout objects take any colour.
            if item.kind != .image, !item.kind.isIOFSymbol {
                CourseItemColorRow(model: model, item: item)
            }
            CourseItemScopeRow(model: model, item: item)
            HStack(spacing: CP.Space.xs) {
                Text("Layer").font(.system(size: CP.fs(13))).foregroundStyle(CP.inkMuted)
                Spacer()
                Button { model.moveCourseItem(item.id, .front) } label: { Label("To front", systemImage: "square.3.layers.3d.top.filled") }
                Button { model.moveCourseItem(item.id, .back) } label: { Label("To back", systemImage: "square.3.layers.3d.bottom.filled") }
            }
            .font(.system(size: CP.fs(12)))
            .buttonStyle(PastelButtonStyle(tone: CP.sand))
            HStack(spacing: CP.Space.s) {
                Button(role: .destructive) { withAnimation(.easeInOut(duration: 0.2)) { model.deleteCourseItem(item.id) } } label: {
                    Label("Delete", systemImage: "trash")
                }
                .buttonStyle(PastelButtonStyle(tone: CP.rose))
                .accessibilityLabel("Delete \(item.kind.label.lowercased())")
                .accessibilityIdentifier("deleteCourseItem")
                Button { withAnimation(.easeInOut(duration: 0.2)) { model.duplicateCourseItem(item.id) } } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
                .buttonStyle(PastelButtonStyle(tone: CP.sand))
                .accessibilityLabel("Duplicate \(item.kind.label.lowercased())")
                .accessibilityIdentifier("duplicateCourseItem")
                .help("Duplicate: a copy 3 mm to the right and down, in front of this object")
                Spacer(minLength: 0)
                Button {
                    commit()
                    withAnimation(.easeInOut(duration: 0.2)) { model.selectedCourseItemID = nil }
                } label: { Text("Done") }
                .buttonStyle(PastelButtonStyle(tone: CP.sand))
                .accessibilityIdentifier("courseItemDone")
            }
            .padding(.top, CP.Space.xs)
        }
        .font(.system(size: CP.fs(14)))
        .tint(CP.sage.strong)
        .padding(.vertical, CP.Space.xs)
        .onAppear {
            // New text (default placeholder content): empty field, ready for typing right away.
            if item.kind == .text, item.text == CourseItem.placeholderText {
                text = ""
                editing = true
            } else {
                text = item.text ?? ""
            }
        }
        // Selecting another object / switching tabs before the keyboard closes: text is still saved.
        .onDisappear(perform: commit)
    }

    private func commit() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t != (item.text ?? "") else { return }
        if t.isEmpty { text = item.text ?? ""; return }
        model.updateCourseItem(item.id) { $0.text = t }
    }
}

/// Object color: quick colors + a free color picker. Color picker changes are coalesced (short delay)
/// so one drag = one undo step.
private struct CourseItemColorRow: View {
    @ObservedObject var model: WorkspaceModel
    let item: CourseItem
    @State private var picked: Color = .clear
    @State private var pending: Task<Void, Never>?

    private var current: String { item.colorHex ?? CourseStyle.isom.colorHex }

    var body: some View {
        VStack(alignment: .leading, spacing: CP.Space.xs) {
            Text("Color")
            HStack(spacing: 8) {
                ForEach(CourseItem.swatches, id: \.self) { hex in
                    Button { apply(hex) } label: {
                        Circle().fill(Color(hexString: hex))
                            .overlay(Circle().strokeBorder(CP.line))
                            .overlay(Circle().strokeBorder(CP.ink, lineWidth: current.uppercased() == hex ? 2.5 : 0).padding(-3))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Color \(hex)")
                    .help("Color \(hex)")
                }
                Spacer(minLength: 0)
                ColorPicker("Other color", selection: Binding(get: { picked }, set: { c in
                    picked = c
                    let hex = UIColor(c).hexString
                    pending?.cancel()
                    pending = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        if !Task.isCancelled { apply(hex) }
                    }
                }), supportsOpacity: false)
                .labelsHidden()
                .accessibilityIdentifier("courseItemColor")
            }
        }
        .onAppear { picked = Color(hexString: current) }
        .onChange(of: item.colorHex) { _, _ in picked = Color(hexString: current) }
    }

    private func apply(_ hex: String) {
        let v = hex.uppercased() == CourseStyle.isom.colorHex.uppercased() ? nil : hex.uppercased()
        guard v != item.colorHex else { return }
        model.updateCourseItem(item.id) { $0.colorHex = v }
    }
}

/// Courses the object appears on: all courses, or a chosen set of courses.
private struct CourseItemScopeRow: View {
    @ObservedObject var model: WorkspaceModel
    let item: CourseItem

    var body: some View {
        let courses = model.courseSet.courses
        let scope = item.scope
        VStack(alignment: .leading, spacing: CP.Space.xs) {
            Toggle("Show on all courses", isOn: Binding(get: { scope == nil }, set: { all in
                model.updateCourseItem(item.id) { i in
                    // Turning off "all": start from the currently open course (or the first course).
                    i.setScope(all ? nil : [model.selectedCourseID ?? courses.first?.id].compactMap { $0 })
                }
            }))
            .disabled(courses.isEmpty)
            .accessibilityIdentifier("courseItemAllCourses")
            if courses.isEmpty {
                Text("Add a course to choose which courses show this object.")
                    .font(.system(size: CP.fs(11))).foregroundStyle(CP.inkMuted)
            }
            if let scope {
                ForEach(courses) { c in
                    let on = scope.contains(c.id)
                    Button {
                        model.updateCourseItem(item.id) { i in
                            var ids = i.scope ?? []
                            if on { ids.removeAll { $0 == c.id } } else { ids.append(c.id) }
                            // At least one course; all checked = all courses.
                            guard !ids.isEmpty else { return }
                            i.setScope(Set(ids) == Set(courses.map(\.id)) ? nil : ids)
                        }
                    } label: {
                        HStack {
                            Image(systemName: on ? "checkmark.square.fill" : "square")
                                .foregroundStyle(on ? Color(hexString: "#A626FF") : CP.inkMuted)
                            Text("Course \(c.name)").foregroundStyle(CP.ink)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, CP.Space.s)
                    .accessibilityLabel("Show on course \(c.name)")
                    .help("Show on course \(c.name)")
                    .accessibilityValue(on ? "selected" : "not selected")
                }
            }
        }
    }
}

// MARK: - Lightweight rows (Equatable: redrawn only when their content changes)

private struct CourseCardView: View, Equatable {
    let name: String
    let subtitle: String
    let selected: Bool
    let isCourse: Bool
    /// None of the course's controls is in the locked map area.
    var outsideMap = false
    let onTap: () -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.name == b.name && a.subtitle == b.subtitle && a.selected == b.selected && a.isCourse == b.isCourse && a.outsideMap == b.outsideMap
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: CP.Space.s) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Color(hexString: "#A626FF") : CP.inkMuted)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.system(size: CP.fs(15), weight: .semibold)).foregroundStyle(CP.ink)
                    Text(subtitle).font(.system(size: CP.fs(12))).foregroundStyle(CP.inkMuted)
                    if outsideMap {
                        Label("Outside the map area", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: CP.fs(12), weight: .medium))
                            .foregroundStyle(CP.rose.strong)
                            .accessibilityIdentifier("courseOutsideMap")
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isCourse ? "Course \(name)" : name)
        .help(isCourse ? "Course \(name)" : name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ControlRowView: View, Equatable {
    let control: ControlPoint
    let label: String
    let number: String
    let detail: String?
    let selected: Bool
    let onTap: () -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.control == b.control && a.label == b.label && a.number == b.number && a.detail == b.detail && a.selected == b.selected
    }

    var body: some View {
        let c = control
        Button(action: onTap) {
            HStack(spacing: CP.Space.s) {
                ControlGlyph(kind: c.kind).frame(width: 18, height: 18)
                Text(verbatim: number).font(CP.mono(12)).foregroundStyle(CP.inkMuted).frame(width: 18, alignment: .trailing)
                Text(verbatim: label).font(CP.mono(14, weight: .semibold)).foregroundStyle(CP.ink).frame(width: 36, alignment: .leading)
                Text(c.description.isEmpty ? (c.kind == .control ? "tap for description" : c.kind.label) : c.description.text)
                    .font(.system(size: CP.fs(13))).foregroundStyle(c.description.isEmpty ? CP.inkMuted : CP.ink).lineLimit(1)
                Spacer(minLength: 2)
                if let detail { Text(verbatim: detail).font(CP.mono(11)).foregroundStyle(CP.inkMuted) }
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 4)
            .background(selected ? CP.sky.fill : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(c.kind.label) \(label)\(number.isEmpty ? "" : ", number \(number)")")
        .help("\(c.kind.label) \(label)\(number.isEmpty ? "" : ", number \(number)")")
    }
}

/// Tiny lock on a tool icon that needs a license key (Starter); nothing on a paid plan.
struct ToolLockBadge: View {
    @ObservedObject private var license = LicenseManager.shared

    var body: some View {
        if !license.isPro {
            Image(systemName: "lock.fill")
                .font(.system(size: CP.fs(8), weight: .bold))
                .foregroundStyle(CP.peach.strong)
                .offset(x: 6, y: 4)
                .accessibilityLabel("Needs a license key")
        }
    }
}

/// Rotation of an IOF point course symbol (702, 710, 712, 713, 715): slider, ±5° steps, quick angles, reset.
private struct CourseSymbolRotationRow: View {
    @ObservedObject var model: WorkspaceModel
    let item: CourseItem

    private var angle: Double { item.rotationDegrees ?? 0 }

    private func set(_ v: Double) {
        // Kept in −180…180, whole degrees; 0 is stored as nil (as drawn).
        var d = v.truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 } else if d <= -180 { d += 360 }
        d = d.rounded()
        model.updateCourseItem(item.id) { $0.rotationDegrees = d == 0 ? nil : d }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CP.Space.xs) {
            HStack {
                Text("Rotation")
                Spacer()
                Text(verbatim: "\(Int(angle))°").font(CP.mono(13))
                Stepper("Rotation", value: Binding(get: { angle }, set: { set($0) }), step: 5).labelsHidden()
                    .accessibilityIdentifier("courseSymbolRotationStepper")
            }
            Slider(value: Binding(get: { angle }, set: { set($0) }), in: -180...180)
                .tint(CP.lavender.strong)
                .accessibilityLabel("Rotation")
                .accessibilityValue("\(Int(angle)) degrees")
                .accessibilityIdentifier("courseSymbolRotation")
            HStack(spacing: CP.Space.xs) {
                ForEach([-90.0, -45, 0, 45, 90, 180], id: \.self) { a in
                    Button { set(a) } label: { Text(verbatim: "\(Int(a))°").font(CP.mono(12)) }
                        .buttonStyle(PastelButtonStyle(tone: angle == a ? CP.lavender : CP.sand))
                        .accessibilityLabel("Rotate to \(Int(a)) degrees")
                }
            }
            Text(item.kind == .mapExchange ? "Turn the triangle towards the next control." :
                 item.kind == .crossingPoint ? "Turn the lines along the direction of the crossing." : "Clockwise; 0° = upright.")
                .font(.system(size: CP.fs(11))).foregroundStyle(CP.inkMuted)
        }
    }
}
