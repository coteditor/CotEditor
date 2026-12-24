//
//  ShortcutField.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2014-12-16.
//
//  ---------------------------------------------------------------------------
//
//  © 2004-2007 nakamuxu
//  © 2014-2026 1024jp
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

import SwiftUI
import AppKit
import Shortcut

struct ShortcutField: NSViewRepresentable {
    
    typealias NSViewType = NSTextField
    
    @Binding var value: Shortcut?
    @Binding var error: Shortcut.CustomizationError?
    
    var validation: ((Shortcut) throws(Shortcut.CustomizationError) -> Void)?
    
    
    func makeNSView(context: Context) -> NSTextField {
        
        let nsView = ShortcutTextField()
        nsView.delegate = context.coordinator
        nsView.formatter = ShortcutFormatter()
        nsView.isEditable = true
        nsView.isBordered = false
        nsView.drawsBackground = false
        
        // type shortcuts with a Roman keyboard layout
        (nsView.cell as? NSTextFieldCell)?.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier]
        
        // fix the alignment to right regardless the UI layout direction
        nsView.alignment = .right
        nsView.baseWritingDirection = .leftToRight
        
        return nsView
    }
    
    
    func updateNSView(_ nsView: NSTextField, context: Context) {
        
        context.coordinator.representable = self
        nsView.objectValue = self.value
    }
    
    
    func makeCoordinator() -> Coordinator {
        
        Coordinator(self)
    }
    
    
    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        
        var representable: ShortcutField
        
        
        /// Creates a coordinator for a shortcut field.
        ///
        /// - Parameter representable: The field whose bindings and validation to use.
        init(_ representable: ShortcutField) {
            
            self.representable = representable
        }
        
        
        func controlTextDidEndEditing(_ obj: Notification) {
            
            guard let sender = obj.object as? NSTextField else { return assertionFailure() }
            
            let shortcut = sender.objectValue as? Shortcut
            
            self.representable.error = nil
            
            // not edited
            guard shortcut != self.representable.value else { return }
            
            if let shortcut {
                do {
                    try self.representable.validation?(shortcut)
                } catch {
                    self.representable.error = error
                    sender.objectValue = self.representable.value  // reset text field
                    NSSound.beep()
                    
                    // make text field edit mode again
                    // -> Wrap with Task to delay a bit (2024-05, macOS 14).
                    Task {
                        sender.window?.makeFirstResponder(sender)
                        AccessibilityNotification.Announcement(error.accessibilityDescription).post()
                    }
                    return
                }
            }
            
            // successfully update data
            self.representable.value = shortcut
            sender.objectValue = self.representable.value  // the binding owner may reject the new value
        }
    }
}


private final class ShortcutTextField: NSTextField, NSTextViewDelegate {
    
    // MARK: Private Properties
    
    private var keyDownMonitor: Any?
    private var windowObservationTask: Task<Void, Never>?
    
    private var accessibilityText: NSAttributedString? {
        
        (self.objectValue as? Shortcut).flatMap { try? NSAttributedString($0.accessibilityLabel, including: \.accessibility) }
    }
    
    
    // MARK: Text Field Methods
    
    isolated deinit {
        
        if let monitor = self.keyDownMonitor {
            NSEvent.removeMonitor(monitor)
        }
        self.windowObservationTask?.cancel()
    }
    
    
    /// Text field turns into edit mode.
    override func becomeFirstResponder() -> Bool {
        
        guard super.becomeFirstResponder() else { return false }
        
        // hide insertion point
        (self.currentEditor() as? NSTextView)?.insertionPointColor = .clear
        
        self.keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [unowned self] event -> NSEvent? in
            guard let shortcut = Shortcut(keyDownEvent: event) else { return event }
            
            if event.keyCode == 53, shortcut.modifiers.isEmpty {  // single Escape
                // treat as cancel
            } else if event.specialKey == .delete, shortcut.modifiers.isEmpty {  // single Delete
                // treat as delete
                self.objectValue = nil
            } else {
                self.objectValue = shortcut
            }
            
            self.window?.makeFirstResponderDiscardingMarkedText(nil)
            
            return nil
        }
        
        self.windowObservationTask?.cancel()
        if let window = self.window {
            self.windowObservationTask = Task.immediate {
                for await _ in NotificationCenter.default.notifications(named: NSWindow.didResignKeyNotification, object: window).map(\.name) {
                    window.makeFirstResponderDiscardingMarkedText(nil)
                }
            }
        }
        
        return true
    }
    
    
    /// Invoked when the editing ends.
    override func textDidEndEditing(_ notification: Notification) {
        
        // restore field editor
        (self.currentEditor() as? NSTextView)?.insertionPointColor = .textInsertionPointColor
        
        // end monitoring key down event
        if let monitor = self.keyDownMonitor {
            NSEvent.removeMonitor(monitor)
            self.keyDownMonitor = nil
        }
        self.windowObservationTask?.cancel()
        self.windowObservationTask = nil
        
        super.textDidEndEditing(notification)
    }
    
    
    // MARK: Accessibility
    
    override func accessibilityValue() -> String? {
        
        self.accessibilityText?.string ?? super.accessibilityValue()
    }
    
    
    override func accessibilityNumberOfCharacters() -> Int {
        
        self.accessibilityText?.length ?? super.accessibilityNumberOfCharacters()
    }
    
    
    override func accessibilityVisibleCharacterRange() -> NSRange {
        
        guard let text = self.accessibilityText else { return super.accessibilityVisibleCharacterRange() }
        
        return NSRange(location: 0, length: text.length)
    }
    
    
    override func accessibilityRange(forLine line: Int) -> NSRange {
        
        guard let text = self.accessibilityText else { return super.accessibilityRange(forLine: line) }
        
        return NSRange(location: 0, length: text.length)
    }
    
    
    override func accessibilitySelectedTextRange() -> NSRange {
        
        (self.accessibilityText != nil) ? NSRange(location: 0, length: 0) : super.accessibilitySelectedTextRange()
    }
    
    
    override func accessibilityString(for range: NSRange) -> String? {
        
        guard self.accessibilityText != nil else { return super.accessibilityString(for: range) }
        
        return self.accessibilityAttributedString(for: range)?.string
    }
    
    
    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        
        guard let text = self.accessibilityText else { return super.accessibilityAttributedString(for: range) }
        
        return text.attributedSubstring(from: NSIntersectionRange(range, NSRange(location: 0, length: text.length)))
    }
    
    
    // MARK: Text View Delegate
    
    func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
        
        // disable contextual menu for field editor
        nil
    }
}
