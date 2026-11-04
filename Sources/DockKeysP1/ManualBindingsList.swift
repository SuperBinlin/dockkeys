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

    init(entries: [ManualBinding], selectedID: UUID?, onSelect: @escaping (UUID?) -> Void, onAdd: @escaping () -> Void, onEdit: @escaping (ManualBinding) -> Void, onToggle: @escaping (ManualBinding) -> Void, onReplace: @escaping (ManualBinding) -> Void, onRemove: @escaping (ManualBinding) -> Void) {
        self.entries = entries; self.onSelect = onSelect; self.onAdd = onAdd; self.onEdit = onEdit; self.onToggle = onToggle; self.onReplace = onReplace; self.onRemove = onRemove
        remove = ActionButton("−") {}; replace = ActionButton("更换应用…") {}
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
            column.title = ["application": "应用", "shortcut": "快捷键", "enabled": "启用"][identifier]!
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
        add.setAccessibilityIdentifier("manual.add"); add.setAccessibilityLabel("添加应用"); add.toolTip = "添加应用"
        remove.perform = { [weak self] in guard let self, let entry = self.selected else { return }; self.onRemove(entry) }
        remove.setAccessibilityIdentifier("manual.remove"); remove.setAccessibilityLabel("移除选中的应用"); remove.toolTip = "移除选中的应用"
        for button in [add, remove] { button.bezelStyle = .smallSquare; button.font = .systemFont(ofSize: 18); button.widthAnchor.constraint(equalToConstant: 32).isActive = true; button.heightAnchor.constraint(equalToConstant: 26).isActive = true }
        replace.perform = { [weak self] in guard let self, let entry = self.selected else { return }; self.onReplace(entry) }
        remove.isEnabled = false; replace.isEnabled = false
        let controls = SettingsUI.horizontal([SettingsUI.horizontal([add, remove], spacing: 0), SettingsUI.text("添加或移除应用", size: 11, secondary: true), SettingsUI.spacer(), replace], spacing: 10)
        let body = SettingsUI.vertical([scroll, controls], spacing: 12)
        body.translatesAutoresizingMaskIntoConstraints = false; addSubview(body)
        NSLayoutConstraint.activate([body.leadingAnchor.constraint(equalTo: leadingAnchor), body.trailingAnchor.constraint(equalTo: trailingAnchor), body.topAnchor.constraint(equalTo: topAnchor), body.bottomAnchor.constraint(equalTo: bottomAnchor), scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 300)])
        if let selectedID, let index = entries.firstIndex(where: { $0.id == selectedID }) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
        if entries.isEmpty {
            let empty = SettingsUI.text("给常用应用留一个快捷键\n点击下方 +，选择你的第一个应用。", size: 14, secondary: true)
            empty.alignment = .center; empty.translatesAutoresizingMaskIntoConstraints = false; scroll.addSubview(empty)
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor).isActive = true
            empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor).isActive = true
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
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
            button.font = .monospacedSystemFont(ofSize: 14, weight: .medium)
            button.toolTip = "点击修改快捷键"; button.setAccessibilityLabel("修改 \(entry.application.name) 的快捷键")
            return centered(button, inset: 12)
        }
        if tableColumn?.identifier.rawValue == "enabled" {
            let toggle = ActionButton("", checked: entry.enabled) { [weak self] in self?.onToggle(entry) }
            toggle.setAccessibilityLabel("启用 \(entry.application.name) 的绑定")
            return centered(toggle, inset: 18)
        }
        let image = NSImageView(image: NSWorkspace.shared.icon(forFile: entry.application.path))
        image.widthAnchor.constraint(equalToConstant: 36).isActive = true; image.heightAnchor.constraint(equalToConstant: 36).isActive = true
        let name = SettingsUI.text(entry.application.name, size: 14, weight: .medium)
        name.maximumNumberOfLines = 1; name.lineBreakMode = .byTruncatingTail
        var text: [NSView] = [name]
        if (try? AppResolver.resolve(entry.application)) == nil { let error = SettingsUI.text("应用不可用，请重新选择", size: 11); error.textColor = .systemOrange; text.append(error) }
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
