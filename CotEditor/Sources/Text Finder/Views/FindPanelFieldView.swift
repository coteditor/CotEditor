//
//  FindPanelFieldView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2016-06-26.
//
//  ---------------------------------------------------------------------------
//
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
import Defaults
import RegexHighlighting
import StringUtils
import TextFind

struct FindPanelFieldView: View {
    
    // -> Not used in code but need to reset focus
    @Environment(\.appearsActive) private var appearsActive
    
    @AppStorage(.findUsesRegularExpression) private var usesRegularExpression: Bool
    @AppStorage(.findIgnoresCase) private var ignoresCase: Bool
    @AppStorage(.findInSelection) private var inSelection: Bool
    @AppStorage(.findRegexUnescapesReplacementString) private var unescapesReplacementString: Bool
    
    @Bindable private var settings: TextFinderSettings = .shared
    @State private var result: FindResult?
    @State private var resultClientIdentifier: ObjectIdentifier?
    @State private var didFindObserver: NotificationCenter.ObservationToken?
    @State private var isPressingShift = false
    @State private var isRegexReferencePresented = false
    @State private var isSettingsPresented = false
    
    @State private var scrollerThickness: Double = 0
    @State private var findMessageWidth: Double = 0
    @State private var replaceMessageWidth: Double = 0
    
    
    var body: some View {
        
        VStack {
            FindTextField(.init("Find", table: "TextFind", comment: "placeholder"),
                          text: $settings.findString,
                          mode: .search,
                          isRegularExpression: self.usesRegularExpression,
                          trailingInset: self.findMessageWidth)
            {
                let action = self.isPressingShift
                    ? #selector((any TextFinderClient).matchPrevious)
                    : #selector((any TextFinderClient).matchNext)
                NSApp.sendAction(action, to: nil, from: nil)
            }
            .onTextChange { _ in
                if self.settings.shouldSearchIncrementally {
                    NSApp.sendAction(#selector((any TextFinderClient).incrementalSearch), to: nil, from: nil)
                }
            }
            .onModifierKeysChanged(mask: .shift) { _, new in self.isPressingShift = new.contains(.shift) }
            .clipShape(.rect(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.separator))
            .overlay(alignment: .top) {
                HStack(alignment: .firstTextBaseline) {
                    HistoryMenu(.init("SearchField.recentMenu.label", defaultValue: "Recent Searches"),
                                defaultKey: .findHistory, systemImage: "magnifyingglass",
                                clearLabel: .init("SearchField.recentMenu.clear.label", defaultValue: "Clear Recent Searches"),
                                value: $settings.findString)
                    Spacer()
                    FindPanelFieldAccessoryView(result: self.findResultMessage,
                                                text: $settings.findString)
                        .onGeometryChange(for: CGFloat.self, of: \.size.width) { self.findMessageWidth = $0 }
                }
                .padding(.trailing, self.scrollerThickness)
            }
            .help(.init("Type the text to search for.", table: "TextFind", comment: "tooltip"))
            .frame(minHeight: 44)
            
            FindTextField(.init("Replace with", table: "TextFind", comment: "placeholder"),
                          text: $settings.replacementString,
                          mode: .replacement(unescapes: self.unescapesReplacementString),
                          isRegularExpression: self.usesRegularExpression,
                          trailingInset: self.replaceMessageWidth)
            .clipShape(.rect(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.separator))
            .overlay(alignment: .top) {
                HStack(alignment: .firstTextBaseline) {
                    HistoryMenu(.init("ReplaceField.recentMenu.label", defaultValue: "Recent Replacements",
                                      comment: "noun; menu item header; refer to Apple’s translation of “Recent Searches”"),
                                defaultKey: .replaceHistory, systemImage: "pencil",
                                clearLabel: .init("ReplaceField.recentMenu.clear.label", defaultValue: "Clear Recent Replacements",
                                                  comment: "verb; menu item; refer to Apple’s translation of “Clear Recent Searches”"),
                                value: $settings.replacementString)
                    Spacer()
                    FindPanelFieldAccessoryView(result: (self.result?.action == .replace) ? self.result?.message : nil,
                                                text: $settings.replacementString)
                        .onGeometryChange(for: CGFloat.self, of: \.size.width) { self.replaceMessageWidth = $0 }
                }
                .padding(.trailing, self.scrollerThickness)
            }
            .help(.init("Type the text to replace the found text.", table: "TextFind", comment: "tooltip"))
            .frame(minHeight: 44)
            
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Toggle(.init("Regular Expression", table: "TextFind", comment: "checkbox"), isOn: $usesRegularExpression)
                        .help(.init("Select to search using regular expressions.", table: "TextFind", comment: "tooltip"))
                        .fixedSize()
                    HelpLink {
                        self.isRegexReferencePresented.toggle()
                    }
                    .help(.init("Show a quick reference for regular expression syntax.", table: "TextFind", comment: "tooltip"))
                    .controlSize(.mini)
                    .detachablePopover(isPresented: $isRegexReferencePresented, arrowEdge: .bottom) {
                        RegularExpressionReferenceView()
                            .scenePadding()
                    }
                }
                Toggle(.init("Ignore Case", table: "TextFind", comment: "checkbox"), isOn: $ignoresCase)
                    .help(.init("Select to ignore case when searching.", table: "TextFind", comment: "tooltip"))
                    .fixedSize()
                Toggle(.init("In Selection", table: "TextFind", comment: "checkbox"), isOn: $inSelection)
                    .help(.init("Select to search only in the selection.", table: "TextFind", comment: "tooltip"))
                    .fixedSize()
                
                Spacer()
                
                Button(.init("Advanced options", table: "TextFind", comment: "accessibility label"), systemImage: "ellipsis") {
                    self.isSettingsPresented.toggle()
                }
                .help(.init("Show advanced options", table: "TextFind", comment: "tooltip"))
                .symbolVariant(.circle)
                .labelStyle(.iconOnly)
                .popover(isPresented: $isSettingsPresented, arrowEdge: .trailing) {
                    FindSettingsView()
                        .scenePadding()
                }
            }
            .controlSize(.small)
        }
        .onAppear {
            self.invalidateScrollerThickness()
        }
        .onChange(of: self.settings.findString) {
            self.result = nil
            self.resultClientIdentifier = nil
        }
        .onChange(of: self.settings.replacementString) {
            if self.result?.action == .replace {
                self.result = nil
                self.resultClientIdentifier = nil
            }
        }
        .onAppear {
            guard self.didFindObserver == nil else { return }
            self.didFindObserver = NotificationCenter.default.addObserver(for: TextFinder.DidFindMessage.self) { message in
                self.result = message.result
                self.resultClientIdentifier = message.clientIdentifier
            }
        }
        .onDisappear {
            self.didFindObserver = nil
        }
        .task {
            for await notification in NotificationCenter.default.notifications(named: NSTextView.didChangeSelectionNotification) {
                guard
                    var result = self.result,
                    result.action == .find,
                    result.currentMatchIndex != nil,
                    let matchedRange = result.matchedRange,
                    let textView = notification.object as? NSTextView,
                    self.resultClientIdentifier == ObjectIdentifier(textView),
                    textView.selectedRanges.count == 1,
                    textView.selectedRange() != matchedRange
                else { continue }
                
                result.currentMatchIndex = nil
                result.matchedRange = nil
                self.result = result
            }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: NSWindow.didResignMainNotification) {
                self.result = nil
                self.resultClientIdentifier = nil
            }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: NSScroller.preferredScrollerStyleDidChangeNotification) {
                self.invalidateScrollerThickness()
            }
        }
        .scenePadding([.top, .horizontal])
        .padding(.bottom, 8)
    }
    
    
    private var findResultMessage: String? {
        
        guard let result, result.action == .find else { return nil }
        
        return result.positionMessage ?? result.message
    }
    
    
    /// Updates the scroller thickness preserving for the Clear button padding.
    private func invalidateScrollerThickness() {
        
        self.scrollerThickness = NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .small, scrollerStyle: NSScroller.preferredScrollerStyle) : 0
    }
}


private struct FindPanelFieldAccessoryView: View {
    
    var result: String?
    @Binding var text: String
    
    
    var body: some View {
        
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let result {
                Text(result)
                    .monospacedDigit()
                    .padding(.horizontal, 2)
                    .foregroundStyle(.secondary)
                    .background(.background)
                    .clipShape(.rect(cornerRadius: 2))
            }
            
            if !self.text.isEmpty {
                Button(.init("Action.clear.label", defaultValue: "Clear"), systemImage: "xmark") {
                    self.text = ""
                }
                .symbolVariant(.circle.fill)
                .buttonStyle(.borderless)
                .labelStyle(.iconOnly)
            }
        }
        .controlSize(.small)
        .padding(5)
    }
}


private struct HistoryMenu: View {
    
    var defaultKey: DefaultKey<[String]>
    
    var titleResource: LocalizedStringResource
    var systemImage: String
    var clearTitleResource: LocalizedStringResource
    
    @Binding var value: String
    
    
    init(_ titleResource: LocalizedStringResource, defaultKey: DefaultKey<[String]>, systemImage: String, clearLabel clearTitleResource: LocalizedStringResource, value: Binding<String>) {
        
        self.defaultKey = defaultKey
        self.titleResource = titleResource
        self.systemImage = systemImage
        self.clearTitleResource = clearTitleResource
        self._value = value
    }
    
    
    var body: some View {
        
        Menu {
            let histories = UserDefaults.standard[self.defaultKey]
            
            if !histories.isEmpty {
                Section(self.titleResource) {
                    ForEach(histories, id: \.self) { string in
                        let title = (string.count <= 64) ? string : (String(string.prefix(64)) + "…")
                        
                        Button(title) {
                            self.value = string
                        }.help(string)
                    }
                }
            }
            Button(self.clearTitleResource, systemImage: "trash") {
                UserDefaults.standard.restore(key: self.defaultKey)
            }.disabled(histories.isEmpty)
        } label: {
            Label(self.titleResource, systemImage: self.systemImage)
                .labelStyle(.iconOnly)
        }
        .buttonStyle(.borderless)
        .frame(minWidth: 34)
        .padding(.vertical, 5)
        .padding(.horizontal, 3)
    }
}


private struct FindTextField: NSViewRepresentable {
    
    typealias NSViewType = NSScrollView
    typealias TextView = FindPanelTextView
    
    
    var prompt: LocalizedStringResource
    @Binding var text: String
    var action: (() -> Void)?
    var onTextChange: ((String) -> Void)?
    
    var mode: RegexParseMode = .search
    var isRegularExpression: Bool = false
    var trailingInset: Double = 0
    
    @Environment(\.layoutDirection) private var layoutDirection
    
    
    init(_ prompt: LocalizedStringResource, text: Binding<String>, mode: RegexParseMode, isRegularExpression: Bool, trailingInset: Double, action: (@MainActor () -> Void)? = nil) {
        
        self.prompt = prompt
        self._text = text
        self.mode = mode
        self.isRegularExpression = isRegularExpression
        self.trailingInset = trailingInset
        self.action = action
    }
    
    
    func makeNSView(context: Context) -> NSScrollView {
        
        let textView = FindPanelTextView()
        textView.allowsUndo = true
        textView.delegate = context.coordinator
        textView.setValue(String(localized: self.prompt), forKey: "placeholderString")  // private property in NSTextView
        textView.setAccessibilityLabel(String(localized: self.prompt))
        
        let scrollView = SynchronizedScrollView()
        scrollView.contentView = FindPanelTextClipView()
        scrollView.documentView = textView
        scrollView.allowsMagnification = true
        scrollView.focusRingType = .exterior
        scrollView.focusRingRadius = 6
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.verticalScroller?.controlSize = .small
        scrollView.horizontalScroller?.controlSize = .small
        scrollView.contentView.automaticallyAdjustsContentInsets = false
        
        return scrollView
    }
    
    
    func updateNSView(_ nsView: NSScrollView, context: Context) {
        
        context.coordinator.representable = self
        
        let textView = nsView.documentView as! TextView
        textView.action = self.action
        if textView.string != self.text, !textView.hasMarkedText() {
            // replace the string only when needed to avoid unexpected cursor move
            textView.replace(with: self.text, range: textView.string.range, selectedRange: nil)
        }
        textView.parseMode = self.mode
        textView.isRegularExpressionMode = self.isRegularExpression
        
        // add extra scroll margin to the trailing side of the textView, so that the entire input can be read
        let leadingKeyPath = (self.layoutDirection == .rightToLeft) ? \NSEdgeInsets.left : \.right
        nsView.contentView.contentInsets[keyPath: leadingKeyPath] = self.trailingInset
        
        if case .search = self.mode {
            // make find text view the initial first responder to focus it on showWindow(_:)
            textView.window?.initialFirstResponder = textView
        }
    }
    
    
    func makeCoordinator() -> Coordinator {
        
        Coordinator(self)
    }
    
    
    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        
        var representable: FindTextField
        
        
        init(_ representable: FindTextField) {
            
            self.representable = representable
        }
        
        
        func textDidChange(_ notification: Notification) {
            
            guard
                let textView = notification.object as? TextView,
                !textView.hasMarkedText(),
                textView.string.compare(self.representable.text, options: .literal) != .orderedSame  // changed by the user
            else { return }
            
            self.representable.text = textView.string
            self.representable.onTextChange?(textView.string)
        }
    }
}


extension FindTextField {
    
    /// Sets a closure to be called whenever the underlying text changes due to user editing.
    ///
    /// - Parameter onTextChange: A closure that receives the latest committed `String` value.
    func onTextChange(_ onTextChange: @MainActor @escaping (String) -> Void) -> Self {
        
        var view = self
        view.onTextChange = onTextChange
        return view
    }
}


// MARK: - Preview

#Preview(traits: .fixedLayout(width: 400, height: 200)) {
    FindPanelFieldView()
}
