import AppKit
import DockKeysCore

/// A native, selectable application/shortcut table with the familiar add/remove controls.
final class ManualBindingsList: NSView, NSTableViewDataSource, NSTableViewDelegate {
    private let entries: [ManualBinding]
    private let table = NSTableView()
    private let remove: ActionButton
    private let replace: ActionButton
    private let onSelect: (UUID?) -> Void
    private let onAdd: () -> Void
    private let onEdit: (ManualBinding) -> Void
    private let onToggle: (ManualBinding) -> Void
    private let onReplace: (ManualBinding) -> Void
    private let onRemove: (ManualBinding) -> Void
    private let conflictingIDs: Set<UUID>

    init(entries: [ManualBinding], selectedID: UUID?, conflictingIDs: Set<UUID> = [], onSelect: @escaping (UUID?) -> Void, onAdd: @escaping () -> Void, onEdit: @escaping (ManualBinding) -> Void, onToggle: @escaping (ManualBinding) -> Void, onReplace: @escaping (ManualBinding) -> Void, onRemove: @escaping (ManualBinding) -> Void) {
        self.entries = entries; self.onSelect = onSelect; self.onAdd = onAdd; self.onEdit = onEdit; self.onToggle = onToggle; self.onReplace = onReplace; self.onRemove = onRemove
        self.conflictingIDs = conflictingIDs
        remove = ActionButton("−") {}; replace = ActionButton(L10n.tr("Replace App…")) {}
        super.init(frame: .zero)
        table.dataSource = self; table.delegate = self
        table.target = self; table.doubleAction = #selector(editSelected)
        table.headerView = NSTableHeaderView(frame: NSRect(x: 0, y: 0, width: 600, height: 24)); table.rowHeight = 68
        table.allowsColumnReordering = false
        table.usesAlternatingRowBackgroundColors = true; table.selectionHighlightStyle = .regular
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.backgroundColor = .controlBackgroundColor
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        for (identifier, width) in [("application", CGFloat(300)), ("shortcut", CGFloat(190)), ("enabled", CGFloat(64))] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier)); column.width = width
            column.title = ["application": L10n.tr("App"), "shortcut": L10n.tr("Shortcuts"), "enabled": L10n.tr("Enabled")][identifier]!
            column.resizingMask = identifier == "application" ? .autoresizingMask : []
            column.minWidth = identifier == "application" ? 160 : width
            table.addTableColumn(column)
        }
        table.columnAutoresizingStyle = .sequentialColumnAutoresizingStyle
        table.setAccessibilityIdentifier("manual.table")
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.borderType = .noBorder; scroll.drawsBackground = true; scroll.backgroundColor = .controlBackgroundColor
        table.frame = NSRect(x: 0, y: 0, width: 600, height: 320); table.autoresizingMask = [.width]
        scroll.documentView = table
        scroll.wantsLayer = true; scroll.layer?.cornerRadius = 13
        let add = ActionButton("+") { [weak self] in self?.onAdd() }
        add.setAccessibilityIdentifier("manual.add"); add.setAccessibilityLabel(L10n.tr("Add an app")); add.toolTip = L10n.tr("Add an app")
        remove.perform = { [weak self] in guard let self, let entry = self.selected else { return }; self.onRemove(entry) }
        remove.setAccessibilityIdentifier("manual.remove"); remove.setAccessibilityLabel(L10n.tr("Remove the selected app")); remove.toolTip = L10n.tr("Remove the selected app")
        for button in [add, remove] { button.bezelStyle = .smallSquare; button.font = .systemFont(ofSize: 18); button.widthAnchor.constraint(equalToConstant: 32).isActive = true; button.heightAnchor.constraint(equalToConstant: 26).isActive = true }
        replace.perform = { [weak self] in guard let self, let entry = self.selected else { return }; self.onReplace(entry) }
        remove.isEnabled = false; replace.isEnabled = false
        let controls = SettingsUI.horizontal([SettingsUI.horizontal([add, remove], spacing: 0), SettingsUI.text(L10n.tr("Add or remove apps"), size: 11, secondary: true), SettingsUI.spacer(), replace], spacing: 10)
        let listArea: NSView
        if entries.isEmpty {
            let surface = SettingsSurface()
            let title = SettingsUI.text(L10n.tr("Add your first app"), size: 17, weight: .semibold)
            let detail = SettingsUI.text(L10n.tr("Choose an app, then assign a shortcut."), size: 12, secondary: true)
            title.alignment = .center; detail.alignment = .center
            let button = ActionButton(L10n.tr("Add App…")) { [weak self] in self?.onAdd() }
            button.setAccessibilityIdentifier("manual.emptyAdd")
            let left = SettingsUI.spacer(), right = SettingsUI.spacer()
            let actions = SettingsUI.horizontal([left, button, right])
            left.widthAnchor.constraint(equalTo: right.widthAnchor).isActive = true
            // Use a normal container rather than an overlay managed by NSScrollView's tiling.
            let empty = SettingsUI.vertical([title, detail, actions], spacing: 12)
            empty.translatesAutoresizingMaskIntoConstraints = false; surface.addSubview(empty)
            NSLayoutConstraint.activate([empty.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
                empty.centerYAnchor.constraint(equalTo: surface.centerYAnchor),
                empty.widthAnchor.constraint(equalTo: surface.widthAnchor, constant: -48)])
            listArea = surface
        } else { listArea = scroll }
        let body = SettingsUI.vertical([listArea, controls], spacing: 12)
        body.translatesAutoresizingMaskIntoConstraints = false; addSubview(body)
        NSLayoutConstraint.activate([body.leadingAnchor.constraint(equalTo: leadingAnchor), body.trailingAnchor.constraint(equalTo: trailingAnchor), body.topAnchor.constraint(equalTo: topAnchor), body.bottomAnchor.constraint(equalTo: bottomAnchor), listArea.heightAnchor.constraint(greaterThanOrEqualToConstant: 300)])
        table.reloadData()
        if let selectedID, let index = entries.firstIndex(where: { $0.id == selectedID }) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    func revealSelection() {
        layoutSubtreeIfNeeded()
        if table.selectedRow >= 0 {
            table.scrollRowToVisible(table.selectedRow)
            _ = scrollToVisible(convert(table.rect(ofRow: table.selectedRow), from: table))
            window?.makeFirstResponder(table)
        }
    }
    @objc private func editSelected() { if let entry = selected { onEdit(entry) } }
    private var selected: ManualBinding? { entries.indices.contains(table.selectedRow) ? entries[table.selectedRow] : nil }
    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }
    func tableViewSelectionDidChange(_ notification: Notification) { remove.isEnabled = selected != nil; replace.isEnabled = selected != nil; onSelect(selected?.id) }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = entries[row]
        if tableColumn?.identifier.rawValue == "shortcut" {
            let button = ActionButton(KeyLabels.text(entry.shortcut)) { [weak self] in
                self?.table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                self?.onEdit(entry)
            }
            button.bezelStyle = .rounded; button.controlSize = .large
            button.heightAnchor.constraint(equalToConstant: 32).isActive = true
            button.font = .monospacedSystemFont(ofSize: button.title.count > 14 ? 11 : 14, weight: .medium)
            button.toolTip = L10n.tr("Click to edit the shortcut"); button.setAccessibilityLabel(L10n.tr("Edit the shortcut for %@", entry.application.name))
            return centered(button, inset: 12)
        }
        if tableColumn?.identifier.rawValue == "enabled" {
            let toggle = ActionButton("", checked: entry.enabled) { [weak self] in self?.onToggle(entry) }
            toggle.setAccessibilityLabel(L10n.tr("Enable the binding for %@", entry.application.name))
            return centered(toggle, inset: 18)
        }
        let image = NSImageView(image: NSWorkspace.shared.icon(forFile: entry.application.path))
        image.widthAnchor.constraint(equalToConstant: 36).isActive = true; image.heightAnchor.constraint(equalToConstant: 36).isActive = true
        let name = SettingsUI.text(entry.application.name, size: 14, weight: .medium)
        name.maximumNumberOfLines = 1; name.lineBreakMode = .byTruncatingTail
        var text: [NSView] = [name]
        if conflictingIDs.contains(entry.id) {
            name.textColor = .systemOrange
            let conflict = SettingsUI.text(L10n.tr("Shortcut conflict: change or disable it"), size: 11); conflict.textColor = .systemOrange; text.append(conflict)
        }
        if (try? AppResolver.resolve(entry.application)) == nil { let error = SettingsUI.text(L10n.tr("App unavailable. Select it again."), size: 11); error.textColor = .systemOrange; text.append(error) }
        let content = SettingsUI.horizontal([image, SettingsUI.vertical(text, spacing: 3)], spacing: 12)
        let cell = NSTableCellView(); cell.textField = name; cell.imageView = image
        content.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(content)
        NSLayoutConstraint.activate([content.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 16), content.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8), content.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        return cell
    }
    private func centered(_ view: NSView, inset: CGFloat) -> NSView {
        let cell = NSView(); view.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(view)
        NSLayoutConstraint.activate([view.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: inset), view.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -inset), view.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        return cell
    }
}
