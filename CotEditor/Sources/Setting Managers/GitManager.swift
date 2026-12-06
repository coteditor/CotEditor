//
//  GitManager.swift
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

import Foundation
import Observation
import Defaults
import GitClient
import URLUtils

@MainActor @Observable final class GitManager {
    
    // MARK: Public Properties
    
    static let shared = GitManager(defaults: .standard)
    
    private(set) var executables: [GitExecutable] = []
    private(set) var globalIgnoreFile: SecurityScopedLocation?
    
    
    // MARK: Private Properties
    
    private let defaults: UserDefaults
    
    private var executablePath: String?
    
    
    // MARK: Lifecycle
    
    private init(defaults: UserDefaults) {
        
        self.defaults = defaults
        self.executablePath = defaults[.gitExecutablePath]
        
        self.loadGlobalIgnoreFile()
        
        Task {
            await self.findExecutables()
        }
    }
    
    
    // MARK: Public Methods
    
    /// The Git executable to use, which is the one in the active developer directory unless the user chooses another.
    var executable: GitExecutable? {
        
        get {
            self.executables.first { $0.url.path(percentEncoded: false) == self.executablePath } ?? self.executables.first
        }
        
        set {
            self.executablePath = newValue?.url.path(percentEncoded: false)
            self.defaults[.gitExecutablePath] = self.executablePath
        }
    }
    
    
    /// Whether Git reads the user's settings in the home folder to find the global ignore file, instead of the file the user chose.
    var readsUserSettings: Bool {
        
        !self.homeScopeURLs.isEmpty
    }
    
    
    /// Finds the Git executables installed with the developer tools.
    func findExecutables() async {
        
        let executables = await GitExecutable.installed()
        
        // -> The executables found can be incomplete when the task is canceled.
        guard !Task.isCancelled else { return }
        
        self.executables = executables
    }
    
    
    /// Sets the file that lists the files for Git to ignore in all repositories.
    ///
    /// - Parameters:
    ///   - url: The file URL the user selected, or `nil` to stop using the file.
    /// - Throws: An error if the bookmark cannot be created.
    func setGlobalIgnoreFile(at url: URL?) throws {
        
        guard let url else {
            self.defaults[.gitGlobalIgnoreFileBookmark] = nil
            self.globalIgnoreFile = nil
            return
        }
        
        let (file, bookmarkData) = try SecurityScopedLocation.makeBookmark(for: url)
        
        self.defaults[.gitGlobalIgnoreFileBookmark] = bookmarkData
        self.globalIgnoreFile = file
    }
    
    
    /// Reads the contents of the given file stored in its Git repository.
    ///
    /// - Parameters:
    ///   - fileURL: The location of the file.
    /// - Returns: The contents, or `nil` if not available.
    func revisions(of fileURL: URL) async -> GitFileRevisions? {
        
        guard let executable else { return nil }
        
        let scopeURLs = FolderAccessManager.shared.scopeURLs(for: fileURL)
        
        return await Self.read(in: fileURL.deletingLastPathComponent(), scopeURLs: scopeURLs) {
            try await executable.revisions(of: fileURL)
        }
    }
    
    
    /// Reads the statuses of the changed files in the given folder in a Git repository.
    ///
    /// - Parameters:
    ///   - directoryURL: The location of the folder.
    /// - Returns: The status, or `nil` if not available.
    func workingTreeStatus(in directoryURL: URL) async -> GitWorkingTreeStatus? {
        
        guard let executable else { return nil }
        
        // -> The file in the user's Git settings takes precedence over the file the user chose if the home folder is allowed to read.
        let homeScopeURLs = self.homeScopeURLs
        let ignoreFileURL = homeScopeURLs.isEmpty ? self.globalIgnoreFile?.securityScopedURL : nil
        let scopeURLs = FolderAccessManager.shared.scopeURLs(for: directoryURL) + homeScopeURLs + [ignoreFileURL].compactMap(\.self)
        let ignoreFile: GitGlobalIgnoreFile? = if !homeScopeURLs.isEmpty {
            .userSettings(homeDirectoryURL: .userHomeDirectory)
        } else if let ignoreFileURL {
            .file(ignoreFileURL)
        } else {
            nil
        }
        
        return await Self.read(in: directoryURL, scopeURLs: scopeURLs) {
            try await executable.workingTreeStatus(in: directoryURL, globalIgnoreFile: ignoreFile)
        }
    }
    
    
    /// Resolves the stored bookmark again if the file that lists the files for Git to ignore was not found.
    func resolveMissingIgnoreFile() {
        
        guard
            let file = self.globalIgnoreFile,
            file.securityScopedURL == nil
        else { return }
        
        self.loadGlobalIgnoreFile()
    }
    
    
    // MARK: Private Methods
    
    /// The security-scoped URLs of the allowed folders that contain the user's Git settings in the home folder.
    private var homeScopeURLs: [URL] {
        
        FolderAccessManager.shared.scopeURLs(for: URL.userHomeDirectory.appending(component: ".gitconfig"))
    }
    
    
    /// Resolves the stored bookmark of the file that lists the files for Git to ignore.
    private func loadGlobalIgnoreFile() {
        
        guard let bookmarkData = self.defaults[.gitGlobalIgnoreFileBookmark] else { return }
        
        guard let resolved = SecurityScopedLocation.resolveBookmark(bookmarkData) else {
            // -> The path stored in the bookmark lets the user know which file is missing.
            if let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmarkData)?.path {
                self.globalIgnoreFile = SecurityScopedLocation(lastKnownPath: path)
            } else {
                self.defaults[.gitGlobalIgnoreFileBookmark] = nil
            }
            return
        }
        
        if resolved.bookmarkData != bookmarkData {
            self.defaults[.gitGlobalIgnoreFileBookmark] = resolved.bookmarkData
        }
        self.globalIgnoreFile = resolved.location
    }
    
    
    /// Reads a Git repository by accessing the given folders.
    ///
    /// - Parameters:
    ///   - directoryURL: The location of the folder where Git runs.
    ///   - scopeURLs: The security-scoped URLs of the folders to access.
    ///   - operation: The work that reads the repository by running Git.
    /// - Returns: The result of the operation, or `nil` if not available.
    @concurrent private static func read<Value: Sendable>(in directoryURL: URL, scopeURLs: [URL], operation: @Sendable () async throws -> Value?) async -> Value? {
        
        let accessingURLs = scopeURLs.filter { $0.startAccessingSecurityScopedResource() }
        defer {
            for url in accessingURLs {
                url.stopAccessingSecurityScopedResource()
            }
        }
        
        // -> Git cannot read the repository where the sandbox doesn't allow.
        guard (try? directoryURL.isReadable) == true else { return nil }
        
        return try? await operation()
    }
}
