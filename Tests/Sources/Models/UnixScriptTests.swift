//
//  UnixScriptTests.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-12-16.
//
//  ---------------------------------------------------------------------------
//
//  © 2026 1024jp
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
import Testing
@testable import CotEditor

@MainActor struct UnixScriptTests {
    
    private let editor = NSTextView(frame: .zero)
    
    
    init() {
        
        self.editor.string = "one\ntwo"
    }
    
    
    @Test(arguments: [
        (UnixScript.OutputType.replaceSelection, 0..<3, "X\ntwo"),
        (.replaceCurrentLine, 1..<1, "Xtwo"),
        (.insertAfterSelection, 0..<3, "oneX\ntwo"),
        (.insertAfterSelection, 1..<1, "oXne\ntwo"),
    ])
    func movedSelection(type: UnixScript.OutputType, selection: Range<Int>, expected: String) throws {
        
        self.editor.selectedRange = NSRange(selection)
        let target = UnixScript.OutputTarget(type: type, editor: self.editor)
        
        self.editor.selectedRange = NSRange(4..<7)
        try target.apply("X", to: self.editor)
        
        #expect(self.editor.string == expected)
    }
    
    
    @Test func editedOutsideSelection() throws {
        
        let storage = try #require(self.editor.textStorage)
        self.editor.selectedRange = NSRange(0..<3)
        let target = UnixScript.OutputTarget(type: .replaceSelection, editor: self.editor)
        
        storage.replaceCharacters(in: NSRange(4..<7), with: "new")
        
        #expect(throws: ScriptError.documentChanged) {
            try UnixScript.handleOutput("X", standardError: nil, target: target, editor: self.editor)
        }
        #expect(self.editor.string == "one\nnew")
    }
    
    
    @Test func standardErrorWithOutput() {
        
        let target = UnixScript.OutputTarget(type: .appendToAllText, editor: self.editor)
        
        #expect(throws: ScriptError.standardError("warning")) {
            try UnixScript.handleOutput("X", standardError: "warning", target: target, editor: self.editor)
        }
        #expect(self.editor.string == "one\ntwoX")
    }
    
    
    @Test func standardErrorAfterEdit() {
        
        let target = UnixScript.OutputTarget(type: .replaceAllText, editor: self.editor)
        self.editor.string = "new"
        
        let message = "\(ScriptError.documentChanged.localizedDescription)\nwarning"
        #expect(throws: ScriptError.standardError(message)) {
            try UnixScript.handleOutput("X", standardError: "warning", target: target, editor: self.editor)
        }
        #expect(self.editor.string == "new")
    }
    
    
    @Test func changedAttributes() throws {
        
        let storage = try #require(self.editor.textStorage)
        let target = UnixScript.OutputTarget(type: .replaceAllText, editor: self.editor)
        
        storage.addAttribute(.foregroundColor, value: NSColor.red, range: NSRange(0..<3))
        try target.apply("X", to: self.editor)
        
        #expect(self.editor.string == "X")
    }
    
    
    @Test func changedDocument() {
        
        let target = UnixScript.OutputTarget(type: .replaceAllText, editor: self.editor)
        let other = NSTextView(frame: .zero)
        other.string = self.editor.string
        
        #expect(throws: ScriptError.documentChanged) {
            try target.apply("X", to: other)
        }
        #expect(other.string == "one\ntwo")
    }
}
