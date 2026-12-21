//
//  GitStatusScanner.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-11-24.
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
import Observation
import GitClient

@MainActor @Observable final class GitStatusScanner {
    
    // MARK: Public Properties
    
    private(set) var workingTreeStatus: GitWorkingTreeStatus?
    
    
    // MARK: Private Properties
    
    private let directoryURL: () -> URL?
    
    private var needsScan = false
    
    private var activationObserver: Task<Void, Never>?
    private var settingsObserver: Task<Void, Never>?
    private var task: Task<Void, Never>?
    
    
    // MARK: Lifecycle
    
    init(directoryURL: @escaping () -> URL?) {
        
        self.directoryURL = directoryURL
        
        // -> The repository can be changed while the user works in other apps.
        self.activationObserver = Task.immediate { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
                self?.invalidate()
            }
        }
        
        self.settingsObserver = Task.immediate { [weak self] in
            let manager = GitManager.shared
            let folderAccessManager = FolderAccessManager.shared
            for await _ in Observations({ (manager.executable, folderAccessManager.allowedFolders, manager.globalIgnoreFile) }).dropFirst() {
                self?.invalidate()
            }
        }
    }
    
    
    // MARK: Public Methods
    
    /// Stops scanning.
    func cancel() {
        
        self.activationObserver?.cancel()
        self.settingsObserver?.cancel()
        self.task?.cancel()
    }
    
    
    /// Reads the statuses of the files in the Git repository again.
    func invalidate() {
        
        // -> A change in the folder can still be notified after the document is closed.
        guard self.settingsObserver?.isCancelled != true else { return }
        
        self.needsScan = true
        
        guard self.task == nil else { return }
        
        self.task = Task {
            defer { self.task = nil }
            
            // -> Scanning one at a time keeps the Git processes from piling up while files keep changing.
            while self.needsScan {
                // wait for successive changes
                guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
                
                self.needsScan = false
                
                let status: GitWorkingTreeStatus? = if let directoryURL = self.directoryURL() {
                    await GitManager.shared.workingTreeStatus(in: directoryURL)
                } else {
                    nil
                }
                
                guard !Task.isCancelled else { return }
                
                self.workingTreeStatus = status
            }
        }
    }
}
