//
//  GitChangeScanner.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-11-23.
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
import Combine
import Observation
import Defaults
import GitClient
import StringUtils

@MainActor @Observable final class GitChangeScanner {
    
    private struct Base {
        
        var revisions: GitFileRevisions
        var encoding: String.Encoding
        var decodedLines: GitFileRevisions.Lines?
    }
    
    
    // MARK: Public Properties
    
    private(set) var changes: GitLineChanges?
    
    var source: () -> (fileURL: URL, encoding: String.Encoding)? = { nil }
    
    
    // MARK: Private Properties
    
    private let textStorage: NSTextStorage
    private let maxLength = 20_000_000
    
    private var base: Base?
    
    private var observers: Set<AnyCancellable> = []
    private var defaultsObserver: DefaultsObservation?
    private var settingsObserver: Task<Void, Never>?
    private var baseTask: Task<Void, Never>?
    private var changesTask: Task<Void, any Error>?
    
    
    // MARK: Lifecycle
    
    init(textStorage: NSTextStorage) {
        
        self.textStorage = textStorage
        
        self.observers = [
            NotificationCenter.default.publisher(for: NSTextStorage.didProcessEditingNotification, object: textStorage)
                .map { $0.object as! NSTextStorage }
                .filter { $0.editedMask.contains(.editedCharacters) }
                .sink { [weak self] _ in self?.updateChanges(delay: .milliseconds(200)) },
            
            // -> The repository can be changed while the user works in other apps.
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
                .sink { [weak self] _ in self?.invalidate() },
        ]
        
        self.defaultsObserver = UserDefaults.standard.observe(.showsGitChanges) { [weak self] _ in
            self?.invalidate()
        }
        
        self.settingsObserver = Task.immediate { [weak self] in
            let manager = GitManager.shared
            let folderAccessManager = FolderAccessManager.shared
            for await _ in Observations({ (manager.executable, folderAccessManager.allowedFolders) }).dropFirst() {
                self?.invalidate()
            }
        }
    }
    
    
    // MARK: Public Methods
    
    /// Stops scanning.
    func cancel() {
        
        self.observers.removeAll()
        self.defaultsObserver?.cancel()
        self.settingsObserver?.cancel()
        self.baseTask?.cancel()
        self.changesTask?.cancel()
    }
    
    
    /// Reads the file contents stored in the Git repository again.
    ///
    /// - Parameters:
    ///   - delay: The time to wait before reading.
    func invalidate(delay: Duration = .zero) {
        
        self.baseTask?.cancel()
        self.baseTask = Task {
            guard (try? await Task.sleep(for: delay)) != nil else { return }
            
            let isAvailable = UserDefaults.standard[.showsGitChanges] && self.textStorage.length <= self.maxLength
            let source = isAvailable ? self.source() : nil
            let revisions: GitFileRevisions? = if let source {
                await GitManager.shared.revisions(of: source.fileURL)
            } else {
                nil
            }
            
            guard
                !Task.isCancelled,
                revisions != self.base?.revisions || source?.encoding != self.base?.encoding
            else { return }
            
            if let revisions, let source {
                let lines: GitFileRevisions.Lines? = await { @concurrent () async in
                    revisions.lines(encoding: source.encoding)
                }()
                
                guard !Task.isCancelled else { return }
                
                self.base = Base(revisions: revisions, encoding: source.encoding, decodedLines: lines)
            } else {
                self.base = nil
            }
            self.updateChanges()
        }
    }
    
    
    // MARK: Private Methods
    
    /// Compares the current content with the file contents stored in the Git repository.
    ///
    /// - Parameters:
    ///   - delay: The time to wait before comparing.
    private func updateChanges(delay: Duration = .zero) {
        
        self.changesTask?.cancel()
        
        guard
            let lines = self.base?.decodedLines,
            self.textStorage.length <= self.maxLength
        else {
            self.changes = nil
            return
        }
        
        self.changesTask = Task {
            try await Task.sleep(for: delay, tolerance: delay / 2)
            
            let string = self.textStorage.string.immutable
            let changes: GitLineChanges = await { @concurrent () async in
                lines.changes(in: string)
            }()
            
            try Task.checkCancellation()
            
            self.changes = changes
        }
    }
}
