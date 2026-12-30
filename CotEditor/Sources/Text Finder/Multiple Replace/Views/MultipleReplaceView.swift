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
import TextFind

struct MultipleReplaceView: View {
    
    var settingName: String?
    var setting: MultipleReplace
    var updateHandler: (String, MultipleReplace) -> Void
    
    @AppStorage(.findInSelection) private var inSelection: Bool
    
    @State private var proxy = MultipleReplaceTableProxy()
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
    
    var settingName: String?
    var setting: MultipleReplace
    var proxy: MultipleReplaceTableProxy
    var updateHandler: (String, MultipleReplace) -> Void
    
    
    func makeNSViewController(context: Context) -> MultipleReplaceViewController {
        
        let viewController: MultipleReplaceViewController = NSStoryboard(name: "MultipleReplaceView", bundle: nil).instantiateInitialController { coder in
            MultipleReplaceViewController(coder: coder, proxy: self.proxy, updateHandler: self.updateHandler)
        }!
        self.proxy.controller = viewController
        
        return viewController
    }
    
    
    func updateNSViewController(_ nsViewController: MultipleReplaceViewController, context: Context) {
        
        nsViewController.change(settingName: self.settingName, setting: self.setting)
    }
}


final class MultipleReplaceViewController: NSViewController, NSUserInterfaceValidations {
    
    private typealias Replacement = MultipleReplace.Replacement
    
    
    // MARK: Public Properties
    
    var settings: MultipleReplace.Settings  { self.definition.settings }
    
    
    // MARK: Private Properties
    
    private let proxy: MultipleReplaceTableProxy
    private let updateHandler: (String, MultipleReplace) -> Void
    private var settingName: String?
    
    private var definition = MultipleReplace()
    private lazy var updateNotificationDebouncer = Debouncer(delay: .seconds(1)) { [weak self] in self?.notifyUpdate() }
    private var settingUpdateObserver: NotificationCenter.ObservationToken?
    
    @IBOutlet private weak var tableView: NSTableView?
    
    
    // MARK: Lifecycle
    
    required init?(coder: NSCoder, proxy: MultipleReplaceTableProxy, updateHandler: @escaping (String, MultipleReplace) -> Void) {
        
        self.proxy = proxy
        self.updateHandler = updateHandler
        
        super.init(coder: coder)
    }
    
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        
        fatalError("init(coder:) has not been implemented")
    }
    
    
    // MARK: View Controller Methods
    
    override func viewDidLoad() {
        
        super.viewDidLoad()
        
        // register dragged type
        self.tableView?.registerForDraggedTypes([.row])
        self.tableView?.setDraggingSourceOperationMask([.delete], forLocal: false)
        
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
        self.tableView?.menu = contextMenu
        
        // set accessibility label to blank or abbreviated columns
        for column in self.tableView?.tableColumns ?? [] where column.headerToolTip != nil {
            column.headerCell.setAccessibilityLabel(column.headerToolTip)
        }
        
        self.settingUpdateObserver = NotificationCenter.default.addObserver(of: ReplacementManager.shared, for: DidManagerUpdateSettingMessage.self) { [weak self] message in
            self?.didUpdateSetting(message.change)
        }
    }
    
    
    override func viewDidDisappear() {
        
        super.viewDidDisappear()
        
        self.updateNotificationDebouncer.fire()
        self.proxy.resultMessage = nil
    }
    
    
    @discardableResult override func commitEditing() -> Bool {
        
        guard super.commitEditing() else { return false }
        
        // commit unsaved changes
        self.endEditing()
        self.updateNotificationDebouncer.fire()
        
        return true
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
    @IBAction func moveRulesUp(_ sender: Any?) {
        
        self.moveRules(at: self.clickedRows, down: false)
    }
    
    
    /// Moves the clicked rules down by one row.
    @IBAction func moveRulesDown(_ sender: Any?) {
        
        self.moveRules(at: self.clickedRows, down: true)
    }
    
    
    // MARK: Public Methods
    
    /// Adds a new replacement rule at the end.
    func add() {
        
        self.endEditing()
        
        let row = self.tableView?.selectedRowIndexes.last?.advanced(by: 1) ?? self.definition.replacements.endIndex
        let replacements: [Replacement] = [.init()]
        
        self.insertReplacements(replacements, at: [row])
        
        guard let tableView = self.tableView else { return }
        
        // start editing automatically
        let column = tableView.column(withIdentifier: .findString)
        tableView.selectRowIndexes([row], byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
        tableView.editColumn(column, row: row, with: nil, select: true)
    }
    
    
    /// Removes selected replacement rules.
    func remove() {
        
        self.endEditing()
        
        guard let tableView = self.tableView else { return assertionFailure() }
        
        let rowIndexes = tableView.selectedRowIndexes
        
        self.removeReplacements(at: rowIndexes)
        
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
    
    
    /// Performs replacement with current set.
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
    
    
    /// Sets another replacement definition.
    ///
    /// - Parameters:
    ///   - settingName: The name of the setting to replace.
    ///   - setting: The setting to replace.
    func change(settingName: String?, setting: MultipleReplace) {
        
        // keep the edits waiting to be saved
        // -> SwiftUI can pass the previous setting again before switching to another one.
        guard
            settingName != self.settingName ||
            (setting != self.definition && !self.updateNotificationDebouncer.isScheduled)
        else { return }
        
        self.endEditing()
        if settingName != self.settingName {
            self.updateNotificationDebouncer.fire()
        } else {
            self.updateNotificationDebouncer.cancel()
        }
        
        self.settingName = settingName
        self.definition = setting
        self.proxy.hasInvalidRule = false
        self.proxy.resultMessage = nil
        
        self.undoManager?.removeAllActions(withTarget: self)
        self.tableView?.reloadData()
        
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
        self.tableView?.reloadData()  // update regex highlight for replacement string
        self.updateNotificationDebouncer.schedule()
    }
    
    
    // MARK: Private Methods
    
    /// Target text view.
    var client: NSTextView? {
        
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
            let tableView = self.tableView,
            let fieldEditor = window.firstResponder as? NSTextView,
            let textField = fieldEditor.delegate as? NSTextField,
            textField.isDescendant(of: tableView)
        else { return }
        
        window.makeFirstResponder(tableView)
    }
    
    
    /// Notifies the update to delegate.
    private func notifyUpdate() {
        
        guard let settingName = self.settingName else { return }
        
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
                self.endEditing()
                self.settingName = nil
                self.updateNotificationDebouncer.cancel()
                
            default:
                break
        }
    }
    
    
    /// The rows of the rules the context menu targets.
    private var clickedRows: IndexSet {
        
        guard let tableView = self.tableView, tableView.clickedRow >= 0 else { return [] }
        
        return tableView.selectedRowIndexes.contains(tableView.clickedRow)
            ? tableView.selectedRowIndexes
            : [tableView.clickedRow]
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
        
        self.proxy.hasSelection = self.tableView?.selectedRowIndexes.isEmpty == false
    }
    
    
    /// Performs undoable insertion of replacement definitions.
    ///
    /// - Parameters:
    ///   - replacements: New replacement definitions to insert.
    ///   - rowIndexes: Rows of definitions to insert.
    private func insertReplacements(_ replacements: [Replacement], at rowIndexes: IndexSet) {
        
        assert(replacements.count == rowIndexes.count)
        
        // register undo
        if let undoManager = self.undoManager {
            undoManager.registerUndo(withTarget: self) { target in
                target.removeReplacements(at: rowIndexes)
            }
            if !undoManager.isUndoing {
                undoManager.setActionName(String(localized: "Insert Rule", table: "MultipleReplace", comment: "verb; undo action name"))
            }
        }
        
        // update data
        self.definition.replacements.insert(replacements, at: rowIndexes)
        
        // update view
        if let tableView = self.tableView {
            tableView.insertRows(at: rowIndexes, withAnimation: .effectGap)
        }
        
        // notify modification
        self.updateNotificationDebouncer.schedule()
    }
    
    
    /// Performs undoable removal of replacement definitions.
    ///
    /// - Parameter rowIndexes: Rows of definitions to remove.
    private func removeReplacements(at rowIndexes: IndexSet) {
        
        // register undo
        if let undoManager = self.undoManager {
            undoManager.registerUndo(withTarget: self) { [replacements = self.definition.replacements.elements(at: rowIndexes)] target in
                target.insertReplacements(replacements, at: rowIndexes)
            }
            if !undoManager.isUndoing {
                undoManager.setActionName(String(localized: "Delete Rules", table: "MultipleReplace", comment: "verb; undo action name"))
            }
        }
        
        // update view
        if let tableView = self.tableView {
            tableView.removeRows(at: rowIndexes, withAnimation: [.slideUp, .effectFade])
        }
        
        // update data
        self.definition.replacements.remove(in: rowIndexes)
        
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
        
        // register undo
        if let undoManager = self.undoManager {
            undoManager.registerUndo(withTarget: self) { [replacements = self.definition.replacements.elements(at: rowIndexes)] target in
                target.updateReplacements(replacements, at: rowIndexes)
            }
            if !undoManager.isUndoing {
                undoManager.setActionName(String(localized: "Edit Rule", table: "MultipleReplace", comment: "verb; undo action name"))
            }
        }
        
        // update data
        for (row, replacement) in zip(rowIndexes, replacements) {
            self.definition.replacements[row] = replacement
        }
        
        // update view
        if let tableView = self.tableView {
            let allColumnIndexes = IndexSet(0..<tableView.numberOfColumns)
            tableView.reloadData(forRowIndexes: rowIndexes, columnIndexes: allColumnIndexes)
        }
        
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
        
        // register undo
        if let undoManager = self.undoManager {
            undoManager.registerUndo(withTarget: self) { target in
                target.moveReplacements(from: destinationRows, to: sourceRows)
            }
            if !undoManager.isUndoing {
                undoManager.setActionName(String(localized: "Move Rules", table: "MultipleReplace", comment: "verb; undo action name"))
            }
        }
        
        // update data
        let draggingItems = self.definition.replacements.elements(at: sourceRows)
        self.definition.replacements.remove(in: sourceRows)
        self.definition.replacements.insert(draggingItems, at: destinationRows)
        
        // update view
        if let tableView = self.tableView {
            tableView.beginUpdates()
            tableView.removeRows(at: sourceRows, withAnimation: [.effectFade, .slideDown])
            tableView.insertRows(at: destinationRows, withAnimation: .effectGap)
            tableView.selectRowIndexes(destinationRows, byExtendingSelection: false)
            tableView.endUpdates()
        }
        
        // notify modification
        self.updateNotificationDebouncer.schedule()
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
            let identifier = tableColumn?.identifier,
            let cellView = tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView
        else { return nil }
        
        cellView.objectValue = switch identifier {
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
            field.unescapesReplacement = self.definition.settings.unescapesReplacementString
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
    
    
    // MARK: Actions
    
    /// Applies edited value to data model.
    @IBAction func didEditTableCell(_ sender: NSControl) {
        
        guard let tableView = self.tableView else { return }
        
        let row = tableView.row(for: sender)
        let column = tableView.column(for: sender)
        
        guard row >= 0, column >= 0 else { return }
        
        // update all selected checkboxes in the same column
        let rowIndex = IndexSet(integer: row)
        let rowIndexes = (sender is NSButton && tableView.selectedRowIndexes.contains(row))
            ? rowIndex.union(tableView.selectedRowIndexes)
            : rowIndex
        
        let identifier = tableView.tableColumns[column].identifier
        
        let replacements: [Replacement] = rowIndexes
            .map { self.definition.replacements[$0] }
            .map { replacement in
                var replacement = replacement
                
                switch sender {
                    case let textField as NSTextField:
                        let value = textField.stringValue
                        switch identifier {
                            case .findString:
                                replacement.findString = value
                            case .replacementString:
                                replacement.replacementString = value
                            case .description:
                                replacement.description = value.isEmpty ? nil : value
                            default:
                                preconditionFailure()
                        }
                        
                    case let checkbox as NSButton:
                        let value = (checkbox.state == .on)
                        switch identifier {
                            case .isEnabled:
                                replacement.isEnabled = value
                            case .ignoresCase:
                                replacement.ignoresCase = value
                            case .usesRegularExpression:
                                replacement.usesRegularExpression = value
                            default:
                                preconditionFailure()
                        }
                        
                    default:
                        preconditionFailure()
                }
                
                return replacement
            }
        
        // -> Text fields send the action also when the editing ends without changes.
        guard replacements != self.definition.replacements.elements(at: rowIndexes) else { return }
        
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
        
        switch operation {
            case .delete:  // ended at the Trash
                guard let rows = session.draggingPasteboard.rows else { return }
                
                self.removeReplacements(at: rows)
                
            default:
                break
        }
    }
}


private extension NSPasteboard {
    
    var rows: IndexSet? {
        
        self.pasteboardItems?
            .compactMap { $0.propertyList(forType: .row) as? Int }
            .reduce(into: IndexSet()) { $0.insert($1) }
    }
}
