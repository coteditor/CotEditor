//
//  MultipleReplaceView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2017-02-19.
//
//  ---------------------------------------------------------------------------
//
//  © 2017-2026 1024jp
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//  https://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//

import AppKit
import SwiftUI
import Defaults
import RegexHighlighting
import TextFind

struct MultipleReplaceView: View {
    
    var settingName: String
    var setting: MultipleReplace
    var proxy: MultipleReplaceTableProxy
    var updateHandler: (String, MultipleReplace) -> Void
    
    @AppStorage(.findInSelection) private var inSelection: Bool
    
    @State private var isSettingsPresented = false
    
    
    var body: some View {
        
        VStack(alignment: .leading) {
            Text("Replace using these rules in order, from top to bottom:", tableName: "MultipleReplace")
            
            MultipleReplaceTableView(settingName: self.settingName, setting: self.setting, proxy: self.proxy, updateHandler: self.updateHandler)
                .frame(minHeight: 120)
            
            HStack(alignment: .firstTextBaseline) {
                ControlGroup {
                    Button(.init("Action.add.label", defaultValue: "Add"), systemImage: "plus") {
                        self.proxy.controller?.add()
                    }
                    .help(.init("Action.add.tooltip", defaultValue: "Add new item"))
                    
                    Button(.init("Action.delete.label", defaultValue: "Delete"), systemImage: "minus") {
                        self.proxy.controller?.remove()
                    }
                    .help(.init("Action.delete.tooltip", defaultValue: "Delete selected items"))
                    .disabled(!self.proxy.hasSelection)
                }
                
                Spacer()
                
                if self.proxy.hasInvalidRule {
                    Label(.init("Invalid rules will be skipped.", table: "MultipleReplace"), systemImage: "exclamationmark.triangle")
                        .symbolVariant(.fill)
                        .symbolRenderingMode(.multicolor)
                        .controlSize(.small)
                }
                
                Button(.init("Advanced options", table: "TextFind", comment: "accessibility label"), systemImage: "ellipsis") {
                    self.isSettingsPresented.toggle()
                }
                .help(.init("Show advanced options", table: "TextFind", comment: "tooltip"))
                .symbolVariant(.circle)
                .labelStyle(.iconOnly)
                .popover(isPresented: $isSettingsPresented, arrowEdge: .trailing) {
                    if let controller = self.proxy.controller {
                        MultipleReplaceSettingsView(settings: controller.settings) { controller.change(settings: $0) }
                            .scenePadding()
                    }
                }
            }
            
            HStack(alignment: .firstTextBaseline) {
                HelpLink(anchor: "howto_multiple_replace")
                
                Spacer()
                
                Text(self.proxy.resultMessage ?? "")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .controlSize(.small)
                    .frame(minWidth: 72, alignment: .trailing)
                
                Toggle(.init("In Selection", table: "TextFind", comment: "checkbox"), isOn: $inSelection)
                    .help(.init("Select to replace only in the selection.", table: "MultipleReplace", comment: "tooltip"))
                    .controlSize(.small)
                    .fixedSize()
                
                Button(.init("Highlight All", table: "TextFind", comment: "verb; button")) {
                    self.proxy.controller?.highlightAll()
                }
                .help(.init("Highlight all matches of the replacement rules.", table: "MultipleReplace", comment: "tooltip"))
                .fixedSize()
                
                Button(.init("Replace All", table: "TextFind", comment: "verb; button")) {
                    self.proxy.controller?.replaceAll()
                }
                .help(.init("Replace all matches according to the replacement rules.", table: "MultipleReplace", comment: "tooltip"))
                .fixedSize()
            }
            .padding(.top, 12)
        }
        .padding(.top, 10)
        .scenePadding([.horizontal, .bottom])
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            self.proxy.controller?.commitEditing()
        }
    }
}


// MARK: - Table

@MainActor @Observable final class MultipleReplaceTableProxy {
    
    fileprivate(set) var hasSelection = false
    fileprivate(set) var hasInvalidRule = false
    fileprivate(set) var resultMessage: String?
    
    @ObservationIgnored fileprivate(set) weak var controller: MultipleReplaceViewController?
}


private struct MultipleReplaceTableView: NSViewControllerRepresentable {
    
    typealias NSViewControllerType = MultipleReplaceViewController
    
    var settingName: String
    var setting: MultipleReplace
    var proxy: MultipleReplaceTableProxy
    var updateHandler: (String, MultipleReplace) -> Void
    
    
    func makeNSViewController(context: Context) -> MultipleReplaceViewController {
        
        let viewController = MultipleReplaceViewController(proxy: self.proxy, updateHandler: self.updateHandler)
        self.proxy.controller = viewController
        
        return viewController
    }
    
    
    func updateNSViewController(_ nsViewController: MultipleReplaceViewController, context: Context) {
        
        // -> A handler invoked during a view update refers to the state at the time when it was created.
        nsViewController.updateHandler = self.updateHandler
        nsViewController.change(settingName: self.settingName, setting: self.setting)
    }
    
    
    static func dismantleNSViewController(_ nsViewController: MultipleReplaceViewController, coordinator: ()) {
        
        nsViewController.commitEditing()
        
        // -> The undo manager belongs to the window and outlives the controller.
        nsViewController.undoManager?.removeAllActions(withTarget: nsViewController)
    }
}


final class MultipleReplaceViewController: NSViewController, NSUserInterfaceValidations {
    
    private typealias Replacement = MultipleReplace.Replacement
    
    
    // MARK: Public Properties
    
    var updateHandler: (String, MultipleReplace) -> Void
    
    var settings: MultipleReplace.Settings  { self.definition.settings }
    
    
    // MARK: Private Properties
    
    private let proxy: MultipleReplaceTableProxy
    private var settingName: String?
    
    private var definition = MultipleReplace()
    private lazy var updateNotificationDebouncer = Debouncer(delay: .seconds(1)) { [weak self] in self?.notifyUpdate() }
    private var settingUpdateObserver: NotificationCenter.ObservationToken?
    
    @ViewLoading private var tableView: NSTableView
    
    
    // MARK: Lifecycle
    
    init(proxy: MultipleReplaceTableProxy, updateHandler: @escaping (String, MultipleReplace) -> Void) {
        
        self.proxy = proxy
        self.updateHandler = updateHandler
        
        super.init(nibName: nil, bundle: nil)
    }
    
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        
        fatalError("init(coder:) has not been implemented")
    }
    
    
    // MARK: View Controller Methods
    
    override func loadView() {
        
        let tableView = NSTableView()
        tableView.style = .fullWidth
        tableView.rowSizeStyle = .default
        tableView.intercellSpacing = NSSize(width: 3, height: 2)
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.allowsColumnReordering = false
        tableView.allowsMultipleSelection = true
        
        let columns = [
            NSTableColumn(.isEnabled,
                          toolTip: String(localized: "Enable", table: "MultipleReplace", comment: "verb; tooltip"),
                          fixedWidth: 20),
            NSTableColumn(.findString,
                          title: String(localized: "Find", table: "MultipleReplace", comment: "table column header")),
            NSTableColumn(.replacementString,
                          title: String(localized: "Replace With", table: "MultipleReplace", comment: "table column header")),
            NSTableColumn(.usesRegularExpression,
                          title: String(localized: "ColumnHeader.re.label", defaultValue: "RE", comment: "RE for Regular Expression"),
                          toolTip: String(localized: "ColumnHeader.re.tooltip", defaultValue: "Regular Expression"),
                          fixedWidth: 28),
            NSTableColumn(.ignoresCase,
                          title: String(localized: "ColumnHeader.ic.label", defaultValue: "IC", comment: "IC for Ignore Case"),
                          toolTip: String(localized: "ColumnHeader.ic.tooltip", defaultValue: "Ignore Case"),
                          fixedWidth: 28),
            NSTableColumn(.description,
                          title: String(localized: "ColumnHeader.description.label", defaultValue: "Description")),
        ]
        for column in columns {
            tableView.addTableColumn(column)
        }
        
        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.borderType = .bezelBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        
        self.view = scrollView
        self.tableView = tableView
    }
    
    
    override func viewDidLoad() {
        
        super.viewDidLoad()
        
        self.tableView.dataSource = self
        self.tableView.delegate = self
        
        self.tableView.registerForDraggedTypes([.row])
        self.tableView.setDraggingSourceOperationMask([.delete], forLocal: false)
        
        let contextMenu = NSMenu()
        contextMenu.items = [
            NSMenuItem(title: String(localized: "Action.moveUp.label", defaultValue: "Move Up"),
                       action: #selector(moveRulesUp), keyEquivalent: ""),
            NSMenuItem(title: String(localized: "Action.moveDown.label", defaultValue: "Move Down"),
                       action: #selector(moveRulesDown), keyEquivalent: ""),
        ]
        for item in contextMenu.items {
            item.target = self
        }
        self.tableView.menu = contextMenu
        
        self.settingUpdateObserver = NotificationCenter.default.addObserver(of: ReplacementManager.shared, for: DidManagerUpdateSettingMessage.self) { [weak self] message in
            self?.didUpdateSetting(message.change)
        }
    }
    
    
    override func viewWillAppear() {
        
        super.viewWillAppear()
        
        // -> AppKit does not post willTerminateNotification while sudden termination is enabled.
        ProcessInfo.processInfo.disableSuddenTermination()
    }
    
    
    override func viewWillDisappear() {
        
        super.viewWillDisappear()
        
        self.commitEditing()
        self.proxy.resultMessage = nil
        
        ProcessInfo.processInfo.enableSuddenTermination()
    }
    
    
    @discardableResult override func commitEditing() -> Bool {
        
        guard super.commitEditing() else { return false }
        
        // commit unsaved changes
        self.endEditing()
        self.updateNotificationDebouncer.fire()
        
        return true
    }
    
    
    override func discardEditing() {
        
        super.discardEditing()
        
        self.endEditing()
        self.updateNotificationDebouncer.cancel()
    }
    
    
    // MARK: Actions
    
    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        
        switch item.action {
            case #selector(moveRulesUp):
                return self.canMoveRules(at: self.clickedRows, down: false)
            case #selector(moveRulesDown):
                return self.canMoveRules(at: self.clickedRows, down: true)
            case nil:
                return false
            default:
                return true
        }
    }
    
    
    /// Moves the clicked rules up by one row.
    @objc private func moveRulesUp(_ sender: Any?) {
        
        self.moveRules(at: self.clickedRows, down: false)
    }
    
    
    /// Moves the clicked rules down by one row.
    @objc private func moveRulesDown(_ sender: Any?) {
        
        self.moveRules(at: self.clickedRows, down: true)
    }
    
    
    // MARK: Public Methods
    
    /// Adds a new replacement rule below the selection, or at the end if no rule is selected.
    func add() {
        
        self.endEditing()
        
        let row = self.tableView.selectedRowIndexes.last?.advanced(by: 1) ?? self.definition.replacements.endIndex
        let replacements: [Replacement] = [.init()]
        
        self.insertReplacements(replacements, at: [row])
        
        // start editing automatically
        let column = self.tableView.column(withIdentifier: .findString)
        self.tableView.selectRowIndexes([row], byExtendingSelection: false)
        self.tableView.scrollRowToVisible(row)
        self.tableView.editColumn(column, row: row, with: nil, select: true)
    }
    
    
    /// Removes selected replacement rules.
    func remove() {
        
        self.endEditing()
        
        self.removeReplacements(at: self.tableView.selectedRowIndexes)
        
        if self.definition.replacements.isEmpty {
            self.add()
        }
    }
    
    
    /// Highlights all matches in the target textView.
    func highlightAll() {
        
        self.endEditing()
        self.proxy.hasInvalidRule = !self.definition.validate()
        self.proxy.resultMessage = nil
        
        guard let textView = self.client else { return NSSound.beep() }
        
        let inSelection = UserDefaults.standard[.findInSelection]
        
        Task {
            self.proxy.resultMessage = try? await textView.highlight(self.definition, inSelection: inSelection)
        }
    }
    
    
    /// Replaces all matches in the target textView.
    func replaceAll() {
        
        self.endEditing()
        self.proxy.hasInvalidRule = !self.definition.validate()
        self.proxy.resultMessage = nil
        
        guard
            let textView = self.client,
            textView.isEditable,
            textView.window?.attachedSheet == nil
        else { return NSSound.beep() }
        
        let inSelection = UserDefaults.standard[.findInSelection]
        
        Task {
            self.proxy.resultMessage = try? await textView.replaceAll(self.definition, inSelection: inSelection)
        }
    }
    
    
    /// Changes the replacement definition to edit.
    ///
    /// - Parameters:
    ///   - settingName: The name of the setting to edit.
    ///   - setting: The setting to edit.
    func change(settingName: String, setting: MultipleReplace) {
        
        if settingName == self.settingName {
            // -> SwiftUI can pass the previous setting while switching definitions.
            guard
                !self.updateNotificationDebouncer.isScheduled,
                setting != self.definition
            else { return }
            
            self.discardEditing()
        } else {
            self.commitEditing()
        }
        
        self.settingName = settingName
        self.definition = setting
        self.proxy.hasInvalidRule = false
        self.proxy.resultMessage = nil
        
        self.undoManager?.removeAllActions(withTarget: self)
        self.tableView.reloadData()
        
        self.invalidateSelection()
    }
    
    
    /// Changes the advanced find options.
    ///
    /// - Parameters:
    ///   - settings: The options to set.
    func change(settings: MultipleReplace.Settings) {
        
        guard self.definition.settings != settings else { return }
        
        self.endEditing()
        self.definition.settings = settings
        self.tableView.reloadData()  // update regex highlight for replacement string
        self.updateNotificationDebouncer.schedule()
    }
    
    
    // MARK: Private Methods
    
    /// The text view to find in.
    private var client: NSTextView? {
        
        NSApp.mainWindow?.firstResponder
            .map { sequence(first: $0, next: \.nextResponder) }?
            .compactMap { $0 as? NSTextView }
            .first { $0 is any TextFinderClient }
    }
    
    
    /// Commits the cell being edited, keeping the focus in the table.
    private func endEditing() {
        
        guard let window = self.viewIfLoaded?.window else { return }
        
        window.discardMarkedTextIfNeeded()
        
        guard
            let fieldEditor = window.firstResponder as? NSTextView,
            let textField = fieldEditor.delegate as? NSTextField,
            textField.isDescendant(of: self.tableView)
        else { return }
        
        window.makeFirstResponder(self.tableView)
    }
    
    
    /// Passes the edited definition to the update handler.
    private func notifyUpdate() {
        
        guard let settingName else { return }
        
        self.updateHandler(settingName, self.definition)
    }
    
    
    /// Adjusts pending updates when the current setting changes.
    ///
    /// - Parameter change: The setting change to apply.
    private func didUpdateSetting(_ change: SettingChange) {
        
        switch change {
            case .updated(from: let oldName, to: let newName) where oldName == self.settingName:
                if oldName == newName {
                    self.updateNotificationDebouncer.cancel()
                } else {
                    self.endEditing()
                    self.settingName = newName
                    self.updateNotificationDebouncer.fire()
                }
                
            case .removed(let name) where name == self.settingName:
                self.discardEditing()
                self.settingName = nil
                
            default:
                break
        }
    }
    
    
    /// The rows of the rules the context menu targets.
    private var clickedRows: IndexSet {
        
        guard self.tableView.clickedRow >= 0 else { return [] }
        
        return self.tableView.selectedRowIndexes.contains(self.tableView.clickedRow)
            ? self.tableView.selectedRowIndexes
            : [self.tableView.clickedRow]
    }
    
    
    /// Returns whether the rules at the given rows can be moved by one row.
    ///
    /// - Parameters:
    ///   - rows: The rows of the rules to move.
    ///   - down: Whether to move the rules down instead of up.
    /// - Returns: `true` if the rules can be moved.
    private func canMoveRules(at rows: IndexSet, down: Bool) -> Bool {
        
        guard let row = down ? rows.last : rows.first else { return false }
        
        return self.definition.replacements.indices.contains(down ? row + 1 : row - 1)
    }
    
    
    /// Moves the rules at the given rows by one row, keeping their order.
    ///
    /// - Parameters:
    ///   - rows: The rows of the rules to move.
    ///   - down: Whether to move the rules down instead of up.
    private func moveRules(at rows: IndexSet, down: Bool) {
        
        self.endEditing()
        
        guard self.canMoveRules(at: rows, down: down) else { return }
        
        let destinationRows = IndexSet(rows.map { down ? $0 + 1 : $0 - 1 })
        
        self.moveReplacements(from: rows, to: destinationRows)
    }
    
    
    /// Updates whether any rule is selected.
    private func invalidateSelection() {
        
        self.proxy.hasSelection = !self.tableView.selectedRowIndexes.isEmpty
    }
    
    
    /// Registers the operation to undo a change of the rules.
    ///
    /// - Parameters:
    ///   - actionName: The name of the action to undo.
    ///   - handler: The operation to undo the change.
    private func registerUndo(actionName: String, handler: @escaping @MainActor (MultipleReplaceViewController) -> Void) {
        
        guard let undoManager else { return }
        
        undoManager.registerUndo(withTarget: self) { target in
            target.endEditing()  // finish editing before the edited row moves or disappears
            handler(target)
        }
        
        // keep the name of the original action while undoing
        if !undoManager.isUndoing {
            undoManager.setActionName(actionName)
        }
    }
    
    
    /// Performs undoable insertion of replacement definitions.
    ///
    /// - Parameters:
    ///   - replacements: New replacement definitions to insert.
    ///   - rowIndexes: Rows of definitions to insert.
    private func insertReplacements(_ replacements: [Replacement], at rowIndexes: IndexSet) {
        
        assert(replacements.count == rowIndexes.count)
        
        self.registerUndo(actionName: String(localized: "Insert Rule", table: "MultipleReplace", comment: "verb; undo action name")) { target in
            target.removeReplacements(at: rowIndexes)
        }
        
        // update data
        self.definition.replacements.insert(replacements, at: rowIndexes)
        
        // update view
        self.tableView.insertRows(at: rowIndexes, withAnimation: .effectGap)
        
        // notify modification
        self.updateNotificationDebouncer.schedule()
    }
    
    
    /// Performs undoable removal of replacement definitions.
    ///
    /// - Parameter rowIndexes: Rows of definitions to remove.
    private func removeReplacements(at rowIndexes: IndexSet) {
        
        let replacements = self.definition.replacements.elements(at: rowIndexes)
        self.registerUndo(actionName: String(localized: "Delete Rules", table: "MultipleReplace", comment: "verb; undo action name")) { target in
            target.insertReplacements(replacements, at: rowIndexes)
        }
        
        // update data
        self.definition.replacements.remove(in: rowIndexes)
        
        // update view
        self.tableView.removeRows(at: rowIndexes, withAnimation: [.slideUp, .effectFade])
        
        // notify modification
        self.updateNotificationDebouncer.schedule()
    }
    
    
    /// Performs undoable replacement definitions' update.
    ///
    /// - Parameters:
    ///   - replacements: New replacement definitions to update.
    ///   - rowIndexes: Rows of definitions to be updated.
    private func updateReplacements(_ replacements: [Replacement], at rowIndexes: IndexSet) {
        
        assert(replacements.count == rowIndexes.count)
        
        let oldReplacements = self.definition.replacements.elements(at: rowIndexes)
        self.registerUndo(actionName: String(localized: "Edit Rule", table: "MultipleReplace", comment: "verb; undo action name")) { target in
            target.updateReplacements(oldReplacements, at: rowIndexes)
        }
        
        // update data
        for (row, replacement) in zip(rowIndexes, replacements) {
            self.definition.replacements[row] = replacement
        }
        
        // update view
        let allColumnIndexes = IndexSet(0..<self.tableView.numberOfColumns)
        self.tableView.reloadData(forRowIndexes: rowIndexes, columnIndexes: allColumnIndexes)
        
        // notify modification
        self.updateNotificationDebouncer.schedule()
    }
    
    
    /// Performs undoable move of replacement definitions.
    ///
    /// - Parameters:
    ///   - sourceRows: Rows of definitions to move.
    ///   - destinationRows: Rows of definitions to place.
    private func moveReplacements(from sourceRows: IndexSet, to destinationRows: IndexSet) {
        
        assert(sourceRows.count == destinationRows.count)
        
        self.registerUndo(actionName: String(localized: "Move Rules", table: "MultipleReplace", comment: "verb; undo action name")) { target in
            target.moveReplacements(from: destinationRows, to: sourceRows)
        }
        
        // update data
        let replacements = self.definition.replacements.elements(at: sourceRows)
        self.definition.replacements.remove(in: sourceRows)
        self.definition.replacements.insert(replacements, at: destinationRows)
        
        // update view
        self.tableView.beginUpdates()
        self.tableView.removeRows(at: sourceRows, withAnimation: [.effectFade, .slideDown])
        self.tableView.insertRows(at: destinationRows, withAnimation: .effectGap)
        self.tableView.selectRowIndexes(destinationRows, byExtendingSelection: false)
        self.tableView.endUpdates()
        
        // notify modification
        self.updateNotificationDebouncer.schedule()
    }
}


// MARK: - Table Components

private final class RuleTableCellView: NSTableCellView {
    
    let control: NSControl
    
    
    init(checkboxToolTip toolTip: String) {
        
        let checkbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        checkbox.controlSize = .small
        checkbox.imagePosition = .imageOnly
        checkbox.toolTip = toolTip
        checkbox.translatesAutoresizingMaskIntoConstraints = false
        
        self.control = checkbox
        
        super.init(frame: .zero)
        
        self.addSubview(checkbox)
        NSLayoutConstraint.activate([
            checkbox.centerXAnchor.constraint(equalTo: self.centerXAnchor),
            checkbox.centerYAnchor.constraint(equalTo: self.centerYAnchor),
        ])
    }
    
    
    init(textField: NSTextField, lineBreakMode: NSLineBreakMode, showsWarning: Bool = false) {
        
        textField.isBordered = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.lineBreakMode = lineBreakMode
        textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField.translatesAutoresizingMaskIntoConstraints = false
        
        self.control = textField
        
        super.init(frame: .zero)
        
        if showsWarning {
            let imageView = NSImageView()
            imageView.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.preferringMulticolor())
            imageView.translatesAutoresizingMaskIntoConstraints = false
            
            self.addSubview(imageView)
            self.imageView = imageView
            NSLayoutConstraint.activate([
                imageView.centerYAnchor.constraint(equalTo: self.centerYAnchor),
                imageView.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -2),
            ])
        }
        
        self.addSubview(textField)
        self.textField = textField
        NSLayoutConstraint.activate([
            textField.centerYAnchor.constraint(equalTo: self.centerYAnchor),
            textField.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 2),
            textField.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -2),
        ])
    }
    
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        
        fatalError("init(coder:) has not been implemented")
    }
}


private extension NSTableColumn {
    
    /// Creates a column for text fields.
    ///
    /// - Parameters:
    ///   - identifier: The identifier of the column.
    ///   - title: The title in the header.
    convenience init(_ identifier: NSUserInterfaceItemIdentifier, title: String) {
        
        self.init(identifier: identifier)
        
        self.title = title
        self.minWidth = 40
    }
    
    
    /// Creates a column for checkboxes.
    ///
    /// - Parameters:
    ///   - identifier: The identifier of the column.
    ///   - title: The abbreviated title in the header.
    ///   - toolTip: The full title of the column.
    ///   - fixedWidth: The width of the column.
    convenience init(_ identifier: NSUserInterfaceItemIdentifier, title: String = "", toolTip: String, fixedWidth: CGFloat) {
        
        self.init(identifier: identifier)
        
        self.title = title
        self.headerToolTip = toolTip
        self.headerCell.alignment = .center
        self.headerCell.setAccessibilityLabel(toolTip)
        self.minWidth = fixedWidth
        self.maxWidth = fixedWidth
        self.resizingMask = []
    }
}


// MARK: - TableView Data Source & Delegate

private extension NSUserInterfaceItemIdentifier {
    
    static let isEnabled = NSUserInterfaceItemIdentifier("isEnabled")
    static let findString = NSUserInterfaceItemIdentifier("findString")
    static let replacementString = NSUserInterfaceItemIdentifier("replacementString")
    static let usesRegularExpression = NSUserInterfaceItemIdentifier("usesRegularExpression")
    static let ignoresCase = NSUserInterfaceItemIdentifier("ignoresCase")
    static let description = NSUserInterfaceItemIdentifier("description")
}


private extension NSPasteboard.PasteboardType {
    
    static let row = NSPasteboard.PasteboardType("com.coteditor.row")
}


extension MultipleReplaceViewController: NSTableViewDelegate {
    
    /// Invoked when the selection did change.
    func tableViewSelectionDidChange(_ notification: Notification) {
        
        self.invalidateSelection()
    }
    
    
    /// Makes table cell view.
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        
        guard
            let replacement = self.definition.replacements[safe: row],
            let identifier = tableColumn?.identifier
        else { return nil }
        
        let cellView = tableView.makeView(withIdentifier: identifier, owner: nil) as? RuleTableCellView ?? self.makeCellView(for: identifier)
        
        cellView.control.objectValue = switch identifier {
            case .isEnabled:
                replacement.isEnabled
            case .findString:
                replacement.findString
            case .replacementString:
                replacement.replacementString
            case .ignoresCase:
                replacement.ignoresCase
            case .usesRegularExpression:
                replacement.usesRegularExpression
            case .description:
                replacement.description
            default:
                preconditionFailure()
        }
        
        // update regex field
        if let field = cellView.textField as? RegularExpressionTextField {
            field.isRegexHighlighted = replacement.isEnabled && replacement.usesRegularExpression
            field.mode = (identifier == .replacementString)
                ? .replacement(unescapes: self.definition.settings.unescapesReplacementString)
                : .search
        }
        
        // update warning icon
        if identifier == .findString, let imageView = cellView.imageView {
            let errorMessage: String? = {
                do throws(TextFind.Error) {
                    try replacement.validate(settings: self.definition.settings)
                } catch {
                    guard let suggestion = error.recoverySuggestion else { return error.localizedDescription }
                    
                    return "[" + error.localizedDescription + "] " + suggestion
                }
                return nil
            }()
            imageView.isHidden = (errorMessage == nil)
            imageView.toolTip = errorMessage
        }
        
        // disable controls if needed
        if identifier != .isEnabled {
            cellView.subviews.lazy
                .compactMap { $0 as? NSControl }
                .forEach { $0.isEnabled = replacement.isEnabled }
        }
        
        return cellView
    }
    
    
    // MARK: Private Methods
    
    /// Creates a cell view for the given column.
    ///
    /// - Parameters:
    ///   - identifier: The identifier of the column.
    /// - Returns: A cell view without a value.
    private func makeCellView(for identifier: NSUserInterfaceItemIdentifier) -> RuleTableCellView {
        
        let cellView: RuleTableCellView = switch identifier {
            case .isEnabled:
                .init(checkboxToolTip: String(localized: "Select to use this replacement rule.", table: "MultipleReplace", comment: "tooltip"))
            case .findString:
                .init(textField: RegularExpressionTextField(string: ""), lineBreakMode: .byTruncatingMiddle, showsWarning: true)
            case .replacementString:
                .init(textField: RegularExpressionTextField(string: ""), lineBreakMode: .byTruncatingMiddle)
            case .usesRegularExpression:
                .init(checkboxToolTip: String(localized: "Select to search using regular expressions.", table: "TextFind", comment: "tooltip"))
            case .ignoresCase:
                .init(checkboxToolTip: String(localized: "Select to ignore case when searching.", table: "TextFind", comment: "tooltip"))
            case .description:
                .init(textField: NSTextField(string: ""), lineBreakMode: .byTruncatingTail)
            default:
                preconditionFailure()
        }
        cellView.identifier = identifier
        cellView.control.target = self
        cellView.control.action = #selector(didEditTableCell)
        
        return cellView
    }
    
    
    // MARK: Actions
    
    /// Applies edited value to data model.
    @objc private func didEditTableCell(_ sender: NSControl) {
        
        let row = self.tableView.row(for: sender)
        let column = self.tableView.column(for: sender)
        
        guard row >= 0, column >= 0 else { return }
        
        // update all selected checkboxes in the same column
        let rowIndexes = (sender is NSButton && self.tableView.selectedRowIndexes.contains(row))
            ? self.tableView.selectedRowIndexes
            : [row]
        
        let identifier = self.tableView.tableColumns[column].identifier
        let text = sender.stringValue
        let isOn = (sender as? NSButton)?.state == .on
        
        let currentReplacements = self.definition.replacements.elements(at: rowIndexes)
        let replacements = currentReplacements.map { replacement in
            var replacement = replacement
            switch identifier {
                case .isEnabled:
                    replacement.isEnabled = isOn
                case .findString:
                    replacement.findString = text
                case .replacementString:
                    replacement.replacementString = text
                case .ignoresCase:
                    replacement.ignoresCase = isOn
                case .usesRegularExpression:
                    replacement.usesRegularExpression = isOn
                case .description:
                    replacement.description = text.isEmpty ? nil : text
                default:
                    preconditionFailure()
            }
            return replacement
        }
        
        // -> Text fields send the action also when the editing ends without changes.
        guard replacements != currentReplacements else { return }
        
        self.updateReplacements(replacements, at: rowIndexes)
    }
}


extension MultipleReplaceViewController: NSTableViewDataSource {
    
    func numberOfRows(in tableView: NSTableView) -> Int {
        
        self.definition.replacements.count
    }
    
    
    /// Sets items per row to drag.
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> any NSPasteboardWriting? {
        
        NSPasteboardItem(pasteboardPropertyList: row, ofType: .row)
    }
    
    
    /// Validates when dragged items come into tableView.
    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        
        // accept only self drag-and-drop
        guard info.draggingSource as? NSTableView == tableView else { return [] }
        
        if dropOperation == .on {
            tableView.setDropRow(row, dropOperation: .above)
        }
        
        return .move
    }
    
    
    /// Inserts dragged items to table.
    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        
        // accept only self drag-and-drop
        guard info.draggingSource as? NSTableView == tableView else { return false }
        
        // obtain original rows from pasteboard
        guard let sourceRows = info.draggingPasteboard.rows else { return false }
        
        let destinationRow = row - sourceRows.count(in: 0..<row)  // real insertion point after removing items to move
        let destinationRows = IndexSet(destinationRow..<(destinationRow + sourceRows.count))
        
        self.moveReplacements(from: sourceRows, to: destinationRows)
        
        return true
    }
    
    
    /// Items are dropped somewhere.
    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        
        guard
            operation == .delete,  // ended at the Trash
            let rows = session.draggingPasteboard.rows
        else { return }
        
        self.removeReplacements(at: rows)
    }
}


private extension NSPasteboard {
    
    var rows: IndexSet? {
        
        self.pasteboardItems?
            .compactMap { $0.propertyList(forType: .row) as? Int }
            .reduce(into: IndexSet()) { $0.insert($1) }
    }
}
