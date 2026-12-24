//
//  TokenTextEditor.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2017-02-28.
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

import SwiftUI
import AppKit
import StringUtils

extension NSTextView {
    
    /// Inserts the string provided by the menu item to the insertion point.
    @IBAction final func insertVariable(_ sender: NSMenuItem) {
        
        guard let string = sender.representedObject as? String else { return assertionFailure() }
        
        let range = self.rangeForUserTextChange
        
        guard self.shouldChangeText(in: range, replacementString: string) else { return }
        
        self.replaceCharacters(in: range, with: string)
        self.didChangeText()
    }
}


struct TokenTextEditor<Variable: TokenRepresentable>: NSViewRepresentable {
    
    typealias NSViewType = NSScrollView
    
    var titleKey: LocalizedStringResource?
    @Binding var text: String?
    
    @Environment(\.isEnabled) private var isEnabled
    
    
    init(_ titleKey: LocalizedStringResource? = nil, text: Binding<String?>) {
        
        self.titleKey = titleKey
        self._text = text
    }
    
    
    func makeNSView(context: Context) -> NSScrollView {
        
        let scrollView = NSTextView.scrollablePlainDocumentContentTextView()
        let textView = scrollView.documentView as! NSTextView
        textView.allowsUndo = true
        textView.textContainerInset = CGSize(width: 4, height: 6)
        textView.font = .systemFont(ofSize: 0)
        textView.delegate = context.coordinator
        textView.textLayoutManager?.delegate = context.coordinator
        context.coordinator.textView = textView
        
        return scrollView
    }
    
    
    func updateNSView(_ nsView: NSScrollView, context: Context) {
        
        guard let textView = nsView.documentView as? NSTextView else { return assertionFailure() }
        
        context.coordinator.text = $text
        
        textView.isEditable = self.isEnabled
        textView.setAccessibilityLabel(self.titleKey.map { String(localized: $0) })
        
        guard textView.string != self.text else { return }
        
        textView.string = self.text ?? ""
        
        // discard the undo history for the previous text
        context.coordinator.undoManager.removeAllActions()
        
        if let storage = textView.textContentStorage {
            context.coordinator.tokenizer.invalidateTokens(in: storage)
        }
    }
    
    
    func makeCoordinator() -> Coordinator {
        
        Coordinator(text: $text)
    }
    
    
    @MainActor final class Coordinator: NSObject, NSTextViewDelegate, NSTextLayoutManagerDelegate {
        
        let tokenizer: Tokenizer
        let undoManager = UndoManager()
        
        var text: Binding<String?>
        weak var textView: NSTextView?
        
        
        init(text: Binding<String?>) {
            
            self.tokenizer = Variable.makeTokenizer()
            self.text = text
            
            super.init()
            
            // -> NSTextView doesn’t notify text changes by undo/redo when using TextKit 2 (2026-12, macOS 27).
            for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(self, selector: #selector(didUndoText), name: name, object: self.undoManager)
            }
        }
        
        
        /// Notifies the text change by undo/redo.
        @objc private func didUndoText(_ notification: Notification) {
            
            self.textView?.didChangeText()
        }
        
        
        // MARK: Text View Delegate
        
        func undoManager(for view: NSTextView) -> UndoManager? {
            
            self.undoManager
        }
        
        
        func textDidChange(_ notification: Notification) {
            
            guard let textView = notification.object as? NSTextView else { return assertionFailure() }
            
            self.text.wrappedValue = textView.string
            if let storage = textView.textContentStorage {
                self.tokenizer.invalidateTokens(in: storage)
            }
        }
        
        
        func textView(_ textView: NSTextView, willChangeSelectionFromCharacterRange oldSelectedCharRange: NSRange, toCharacterRange newSelectedCharRange: NSRange) -> NSRange {
            
            // select token by selecting word
            guard
                textView.selectionGranularity == .selectByWord,
                let effectiveRange = textView.textStorage?.longestEffectiveRange(of: .token, at: oldSelectedCharRange.location)
            else { return newSelectedCharRange }
            
            return effectiveRange
        }
        
        
        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            
            switch commandSelector {
                case #selector(NSTextView.deleteBackward):
                    // delete whole token if cursor located at the end of a token
                    let selectedRange = textView.selectedRange
                    guard
                        selectedRange.isEmpty,
                        selectedRange.location > 0,
                        let effectiveRange = textView.textStorage?.longestEffectiveRange(of: .token, at: selectedRange.location - 1),
                        effectiveRange.upperBound == selectedRange.location
                    else { return false }
                    
                    textView.replace(with: "", range: effectiveRange, selectedRange: nil)
                    return true
                    
                default:
                    return false
            }
        }
        
        
        // MARK: Text Layout Manager Delegate
        
        nonisolated func textLayoutManager(_ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation, in textElement: NSTextElement) -> NSTextLayoutFragment {
            
            TokenLayoutFragment(textElement: textElement, range: textElement.elementRange)
        }
    }
}


// MARK: Private APIs

private extension Tokenizer {
    
    /// Updates token highlights in text storage.
    ///
    /// - Parameter storage: The text content storage.
    func invalidateTokens(in storage: NSTextContentStorage) {
        
        guard let textStorage = storage.textStorage else { return }
        
        storage.performEditingTransaction {
            textStorage.removeAttribute(.token, range: textStorage.range)
            textStorage.addAttribute(.foregroundColor, value: NSColor.labelColor, range: textStorage.range)
            
            self.tokenize(textStorage.string) { _, range, keywordRange in
                textStorage.addAttribute(.token, value: UUID(), range: range)
                textStorage.addAttribute(.foregroundColor, value: NSColor.tokenBracketColor, range: range)
                textStorage.addAttribute(.foregroundColor, value: NSColor.tokenTextColor, range: keywordRange)
            }
        }
    }
}


private extension NSAttributedString.Key {
    
    static let token = NSAttributedString.Key("token")
}


private final class TokenLayoutFragment: NSTextLayoutFragment {
    
    override func draw(at point: CGPoint, in context: CGContext) {
        
        // draw capsules
        context.saveGState()
        
        for lineFragment in self.textLineFragments {
            lineFragment.attributedString.enumerateAttribute(.token, type: UUID.self, in: lineFragment.characterRange) { _, range, _ in
                let lineBounds = lineFragment.typographicBounds
                let lowerBound = lineFragment.locationForCharacter(at: range.lowerBound).x
                let upperBound = lineFragment.locationForCharacter(at: range.upperBound).x
                
                let frameRect = NSRect(x: lowerBound, y: lineBounds.minY,
                                       width: upperBound - lowerBound, height: lineBounds.height)
                let radius = frameRect.height / 3
                
                context.addPath(CGPath(roundedRect: frameRect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            }
        }
        
        if !context.isPathEmpty {
            context.setFillColor(NSColor.tokenBackgroundColor.cgColor)
            context.fillPath()
        }
        context.restoreGState()
        
        // draw text
        super.draw(at: point, in: context)
    }
}


private extension NSColor {
    
    static let tokenTextColor = NSColor(name: "tokenTextColor") { appearance in
        NSColor.selectedControlColor.blended(withFraction: 0.7, of: appearance.isDark ? .white : .black)!
    }
    
    static let tokenBracketColor = NSColor(name: "tokenBracketColor") { appearance in
        NSColor.selectedControlColor.blended(withFraction: 0.3, of: appearance.isDark ? .white : .black)!
    }
    
    static let tokenBackgroundColor = NSColor(name: "tokenBackgroundColor") { appearance in
        NSColor.selectedControlColor.withAlphaComponent(appearance.isDark ? 0.5 : 0.3)
    }
}


// MARK: - Preview

#Preview {
    @Previewable @State var text: String? = "abc<<<CURSOR>>><<<CURSOR>>>defg\n<<<SELECTION>>>abc"
    
    TokenTextEditor<Snippet.Variable>(text: $text)
}
