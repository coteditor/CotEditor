//
//  UnixScript.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2017-10-28.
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

import Foundation
import AppKit.NSDocument
import Shortcut
import StringUtils
import URLUtils

struct UnixScript: Script {
    
    // MARK: Script Properties
    
    let url: URL
    let name: String
    let shortcut: Shortcut?
    
    
    // MARK: Script Methods
    
    /// Executes the script.
    ///
    /// - Throws: `ScriptError` by the script,`ScriptFileError`, or any errors on script loading.
    func run() async throws {
        
        guard self.url.isReachable else {
            throw ScriptFileError(.existence, url: self.url)
        }
        guard try self.url.resourceValues(forKeys: [.isExecutableKey]).isExecutable ?? false else {
            throw ScriptFileError(.permission, url: self.url)
        }
        guard let script = try? String(contentsOf: self.url, encoding: .utf8), !script.isEmpty else {
            throw ScriptFileError(.read, url: self.url)
        }
        
        let inputType = InputType(scanning: script)
        let outputType = OutputType(scanning: script)
        let task = try UserUnixTask(url: self.url)
        
        try await Self.execute(task, inputType: inputType, outputType: outputType)
    }
    
    
    // MARK: Private Methods
    
    /// Runs the task with the input and output target captured together.
    ///
    /// - Parameters:
    ///   - task: The script task to execute.
    ///   - inputType: The source of the standard input, if specified.
    ///   - outputType: The destination of the standard output, if specified.
    /// - Throws: A `ScriptError` or an error from the task.
    @MainActor private static func execute(_ task: UserUnixTask, inputType: InputType?, outputType: OutputType?) async throws {
        
        weak let document = (DocumentController.shared as! DocumentController).currentPlainTextDocument
        
        // trim now so that the scheduled trimming doesn't change the text while the script runs
        document?.textViews.forEach { ($0 as? EditorTextView)?.performScheduledWhitespaceTrimming() }
        
        let input = try inputType.map { try Self.readInput(type: $0, editor: document?.textView) }
        let target = outputType.map { OutputTarget(type: $0, editor: document?.textView) }
        let arguments: [String] = [document?.fileURL?.path(percentEncoded: false)].compactMap(\.self)
        
        try await task.execute(arguments: arguments, input: input, capturesOutput: target != nil)
        
        // read both streams successfully before applying the output to the document
        let output = try await task.output
        let standardError = try await task.error
        
        try Self.handleOutput(output, standardError: standardError, target: target, editor: document?.textView)
    }
}


// MARK: - Script Input and Output

private extension UnixScript {
    
    enum InputType: String, ScriptToken {
        
        case selection = "Selection"
        case currentLine = "CurrentLine"
        case allText = "AllText"
        
        static let token = "CotEditorXInput"
    }
    
    
    enum OutputType: String, ScriptToken {
        
        case replaceSelection = "ReplaceSelection"
        case replaceCurrentLine = "ReplaceCurrentLine"
        case replaceAllText = "ReplaceAllText"
        case insertAfterSelection = "InsertAfterSelection"
        case appendToAllText = "AppendToAllText"
        case newDocument = "NewDocument"
        case pasteboard = "Pasteboard"
        
        static let token = "CotEditorXOutput"
    }
    
    
    /// Reads the document content.
    ///
    /// - Parameters:
    ///   - type: The type of input target.
    ///   - editor: The editor to read the input.
    /// - Returns: The read string.
    /// - Throws: `ScriptError`.
    @MainActor private static func readInput(type: InputType, editor: NSTextView?) throws(ScriptError) -> String {
        
        guard let editor else { throw .noInputTarget }
        
        switch type {
            case .selection:
                return editor.selectedString
            case .currentLine:
                let string = editor.string as NSString
                return string.substring(with: string.lineRange(for: editor.selectedRange))
            case .allText:
                return editor.string.immutable
        }
    }
    
    
    /// Applies the output and reports any diagnostics, even if the output cannot be applied.
    ///
    /// - Parameters:
    ///   - output: The captured standard output, if any.
    ///   - standardError: The text written to standard error, if any.
    ///   - target: The destination captured when the script started.
    ///   - editor: The current editor of the original document.
    /// - Throws: A `ScriptError` if applying the output fails or the script wrote to standard error.
    @MainActor private static func handleOutput(_ output: String?, standardError: String?, target: OutputTarget?, editor: NSTextView?) throws(ScriptError) {
        
        if let target, let output {
            do {
                try target.apply(output, to: editor)
            } catch {
                guard let standardError else { throw error }
                throw .standardError("\(error.localizedDescription)\n\(standardError)")
            }
        }
        
        if let standardError {
            throw .standardError(standardError)
        }
    }
    
    
    /// The destination of one script invocation.
    @MainActor final class OutputTarget {
        
        private let type: OutputType
        private let range: NSRange?
        private weak var textStorage: NSTextStorage?
        private var observer: (any NSObjectProtocol)?
        
        
        /// Records the destination and observes character edits until the script finishes.
        ///
        /// - Parameters:
        ///   - type: The output target specified by the script.
        ///   - editor: The editor active when reading the input.
        init(type: OutputType, editor: NSTextView?) {
            
            self.type = type
            self.range = editor.flatMap { type.range(in: $0) }
            
            guard self.range != nil, let textStorage = editor?.textStorage else { return }
            
            self.textStorage = textStorage
            self.observer = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification,
                                                                   object: textStorage, queue: .main) { [weak self] notification in
                let textStorage = notification.object as! NSTextStorage
                
                guard textStorage.editedMask.contains(.editedCharacters) else { return }
                
                MainActor.assumeIsolated {
                    self?.textStorage = nil
                }
            }
        }
        
        
        isolated deinit {
            
            self.observer.map(NotificationCenter.default.removeObserver)
        }
    }
}


private extension UnixScript.OutputTarget {
    
    /// Applies the script output if the original destination is still valid.
    ///
    /// - Parameters:
    ///   - output: The output string.
    ///   - editor: The current editor of the original document.
    /// - Throws: A `ScriptError` if the output cannot be applied.
    func apply(_ output: String, to editor: NSTextView?) throws(ScriptError) {
        
        switch self.type {
            case .replaceSelection,
                 .replaceCurrentLine,
                 .replaceAllText,
                 .insertAfterSelection,
                 .appendToAllText:
                guard let editor, let range = self.range else { throw .noOutputTarget }
                guard editor.isEditable else { throw .notEditable }
                guard
                    let textStorage = self.textStorage,
                    editor.textStorage === textStorage
                else { throw .documentChanged }
                
                let selectedRange = NSRange(location: range.location, length: output.length)
                
                editor.replace(with: output, range: range, selectedRange: selectedRange)
                
            case .newDocument:
                guard !output.isEmpty else { return }  // create document only when output is available
                do {
                    try (DocumentController.shared as! DocumentController).openUntitledDocument(content: output)
                } catch {
                    throw .standardError(error.localizedDescription)
                }
                
            case .pasteboard:
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(output, forType: .string)
        }
    }
}


private extension UnixScript.OutputType {
    
    /// Returns the range that would receive the script output.
    ///
    /// - Parameter editor: The editor to inspect.
    /// - Returns: The replacement range, or `nil` for output outside the document.
    @MainActor func range(in editor: NSTextView) -> NSRange? {
        
        switch self {
            case .replaceSelection:
                editor.selectedRange
            case .replaceCurrentLine:
                (editor.string as NSString).lineRange(for: editor.selectedRange)
            case .replaceAllText:
                editor.textStorage?.range
            case .insertAfterSelection:
                NSRange(location: editor.selectedRange.upperBound, length: 0)
            case .appendToAllText:
                NSRange(location: (editor.string as NSString).length, length: 0)
            case .newDocument, .pasteboard:
                nil
        }
    }
}


// MARK: - ScriptToken

private protocol ScriptToken {
    
    static var token: String { get }
}


private extension ScriptToken where Self: RawRepresentable, Self.RawValue == String {
    
    /// Reads the type from script.
    ///
    /// - Parameter script: The script source.
    init?(scanning script: String) {
        
        let regex = try! Regex("%%%\\{\(Self.token)=(?<value>\\w+)\\}%%%", as: (Substring, value: Substring).self)
        
        guard let result = script.firstMatch(of: regex) else { return nil }
        
        self.init(rawValue: String(result.value))
    }
}
