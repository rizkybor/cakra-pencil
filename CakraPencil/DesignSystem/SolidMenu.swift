import SwiftUI

/// One row of a `SolidMenu`.
struct MenuItem: Identifiable {
    enum Kind {
        case action(() -> Void)
        case toggle(Binding<Bool>)
        case divider
    }

    let id = UUID()
    var title: String
    var icon: String?
    /// Custom icon (e.g. an IOF description pictogram); wins over `icon`.
    var image: Image?
    var role: ButtonRole?
    var checked = false
    var disabled = false
    /// Section header shown above the first row of a run of rows with the same section.
    var section: String?
    /// Accessibility identifier of the row (UI tests).
    var identifier: String?
    var kind: Kind

    static func action(_ title: String, icon: String? = nil, image: Image? = nil, role: ButtonRole? = nil, checked: Bool = false,
                       disabled: Bool = false, section: String? = nil, identifier: String? = nil,
                       _ run: @escaping () -> Void) -> MenuItem {
        MenuItem(title: title, icon: icon, image: image, role: role, checked: checked, disabled: disabled, section: section,
                 identifier: identifier, kind: .action(run))
    }

    static func toggle(_ title: String, isOn: Binding<Bool>, section: String? = nil) -> MenuItem {
        MenuItem(title: title, section: section, kind: .toggle(isOn))
    }

    static var divider: MenuItem { MenuItem(title: "", kind: .divider) }
}

/// Dropdown menu with a solid panel (no translucent system menu / glass): a button that opens a popover listing
/// `items`. Picking an action closes the popover first and then runs it, so actions that present a sheet or file
/// picker work. Toggles stay open. Same on iPad and Mac.
struct SolidMenu<Label: View>: View {
    let items: [MenuItem]
    var width: CGFloat = 280
    /// false: the label keeps the surrounding button style (e.g. inside a `ButtonGroup`).
    var plain = true
    /// Set: a List / Grid switch on top; Grid shows only the item images (name as tooltip). The choice is remembered
    /// under this key (shared by every menu with the same key).
    var gridKey: String?
    @ViewBuilder var label: () -> Label

    @State private var showing = false
    @State private var pending: (() -> Void)?

    var body: some View {
        Button { showing = true } label: { label() }
            .modifier(PlainButton(on: plain))
            .popover(isPresented: $showing) {
                SolidMenuList(items: items, width: width, gridKey: gridKey) { action in
                    pending = action
                    showing = false
                }
                .presentationBackground(CP.paper)
                .presentationCompactAdaptation(.popover)
            }
            .onChange(of: showing) { _, open in
                guard !open, let run = pending else { return }
                pending = nil
                // After the popover is gone, so the action may present something itself.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { run() }
            }
    }
}

private struct PlainButton: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.buttonStyle(.plain) } else { content }
    }
}

private struct SolidMenuList: View {
    let items: [MenuItem]
    let width: CGFloat
    let gridKey: String?
    let pick: (@escaping () -> Void) -> Void
    @AppStorage private var grid: Bool
    /// Grid: the tile under the pointer or long-pressed (its code and name are shown above the grid).
    @State private var focused: String?
    /// Set by a long press so the release that follows doesn't pick the tile.
    @State private var heldTile: UUID?

    init(items: [MenuItem], width: CGFloat, gridKey: String?, pick: @escaping (@escaping () -> Void) -> Void) {
        self.items = items
        self.width = width
        self.gridKey = gridKey
        self.pick = pick
        _grid = AppStorage(wrappedValue: false, "solidMenuGrid." + (gridKey ?? "none"))
    }

    var body: some View {
        VStack(spacing: 0) {
            if gridKey != nil {
                Picker("View", selection: $grid) {
                    Image(systemName: "list.bullet").accessibilityLabel("List").tag(false)
                    Image(systemName: "square.grid.3x3").accessibilityLabel("Grid").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 120)
                .padding(.top, CP.Space.s)
                .padding(.bottom, CP.Space.xs)
                .accessibilityIdentifier("menuViewMode")
            }
            if gridKey != nil && grid { gridBody } else { listBody }
        }
        .frame(width: width)
        .background(CP.paper)
    }

    /// Icons only, in sections; rows without an image ("—") become a text tile.
    private var gridBody: some View {
        let tile: CGFloat = CP.isMac ? 40 : 50
        let sections = items.reduce(into: [(title: String?, items: [MenuItem])]()) { acc, item in
            guard case .action = item.kind else { return }
            if let last = acc.last, last.title == item.section { acc[acc.count - 1].items.append(item) } else { acc.append((item.section, [item])) }
        }
        let checked = items.first { $0.checked && $0.image != nil }?.title
        return VStack(spacing: 0) {
        // Code and name of the hovered / long-pressed tile (touch has no tooltips), else of the chosen symbol.
        Text(focused ?? checked ?? (CP.isMac ? "Point at a symbol to see its code and name" : "Touch and hold a symbol to see its code and name"))
            .font(.system(size: CP.fs(13), weight: focused ?? checked != nil ? .semibold : .regular))
            .foregroundStyle(focused ?? checked != nil ? CP.ink : CP.inkMuted)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, CP.Space.m)
            .padding(.vertical, CP.Space.xs)
            .accessibilityIdentifier("menuGridName")
        Rectangle().fill(CP.line).frame(height: 1)
        ScrollView {
            VStack(alignment: .leading, spacing: CP.Space.xs) {
                ForEach(Array(sections.enumerated()), id: \.offset) { _, sec in
                    if let title = sec.title {
                        Text(title)
                            .font(.system(size: CP.fs(11), weight: .semibold))
                            .foregroundStyle(CP.inkMuted)
                            .padding(.top, CP.Space.xs)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: tile, maximum: tile), spacing: 4)], alignment: .leading, spacing: 4) {
                        ForEach(sec.items) { item in gridTile(item, size: tile) }
                    }
                }
            }
            .padding(.horizontal, CP.Space.m)
            .padding(.vertical, CP.Space.xs)
        }
        .frame(maxHeight: 460)
        .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func gridTile(_ item: MenuItem, size: CGFloat) -> some View {
        if case let .action(run) = item.kind {
            Button(role: item.role) {
                if heldTile == item.id { heldTile = nil } else { pick(run) }
            } label: {
                Group {
                    if let image = item.image {
                        image.resizable().scaledToFit().padding(size * 0.18)
                    } else {
                        Text(item.title).font(.system(size: CP.fs(14), weight: .semibold))
                    }
                }
                .foregroundStyle(item.checked ? CP.lavender.strong : CP.ink)
                .frame(width: size, height: size)
                .background(item.checked ? CP.lavender.fill : CP.paper2,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(item.checked ? CP.lavender.strong : CP.line, lineWidth: item.checked ? 1.5 : 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(SolidMenuRowStyle())
            .disabled(item.disabled)
            // Tooltip (Mac, iPad pointer), the name line on hover, and on touch a long press shows the name without picking.
            .help(item.title)
            .onHover { inside in
                if inside { focused = item.title } else if focused == item.title { focused = nil }
            }
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.35).onEnded { _ in
                focused = item.title
                heldTile = item.id
            })
            .accessibilityLabel(item.title)
            .accessibilityIdentifier(item.identifier ?? "menuItem")
            .accessibilityAddTraits(item.checked ? .isSelected : [])
        }
    }

    private var listBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    if let section = item.section, i == 0 || items[i - 1].section != section {
                        Text(section)
                            .font(.system(size: CP.fs(11), weight: .semibold))
                            .foregroundStyle(CP.inkMuted)
                            .padding(.horizontal, CP.Space.m)
                            .padding(.top, i == 0 ? CP.Space.xs : CP.Space.s)
                            .padding(.bottom, 2)
                    }
                    row(item)
                }
            }
            .padding(.vertical, CP.Space.xs)
        }
        .frame(maxHeight: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func row(_ item: MenuItem) -> some View {
        switch item.kind {
        case .divider:
            Rectangle().fill(CP.line).frame(height: 1).padding(.vertical, 4)
        case let .toggle(isOn):
            Toggle(isOn: isOn) { Text(item.title).font(.system(size: CP.fs(14))).foregroundStyle(CP.ink) }
                .tint(CP.sage.strong)
                .padding(.horizontal, CP.Space.m)
                .frame(minHeight: CP.isMac ? 30 : 40)
        case let .action(run):
            Button(role: item.role) { pick(run) } label: {
                HStack(spacing: CP.Space.s) {
                    Group {
                        if item.checked {
                            Image(systemName: "checkmark").font(.system(size: CP.fs(12), weight: .bold))
                        } else if let image = item.image {
                            image.resizable().scaledToFit()
                        } else if let icon = item.icon {
                            Image(systemName: icon)
                        }
                    }
                    .frame(width: 20, height: 18)
                    Text(item.title).lineLimit(2)
                    Spacer(minLength: 0)
                }
                .font(.system(size: CP.fs(14), weight: item.checked ? .semibold : .regular))
                .foregroundStyle(item.role == .destructive ? CP.rose.strong : CP.ink)
                .padding(.horizontal, CP.Space.m)
                .frame(minHeight: CP.isMac ? 30 : 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(SolidMenuRowStyle())
            .disabled(item.disabled)
            .accessibilityLabel(item.title)
            .accessibilityIdentifier(item.identifier ?? "menuItem")
            .accessibilityAddTraits(item.checked ? .isSelected : [])
        }
    }
}

private struct SolidMenuRowStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? CP.sand.fill : Color.clear)
            .opacity(isEnabled ? 1 : 0.4)
    }
}
