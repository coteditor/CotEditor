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
    
    struct Location: Identifiable, Equatable {
        
        var lastKnownPath: String
        var securityScopedURL: URL?
        
        var id: String  { self.lastKnownPath }
    }
    
    
    // MARK: Public Properties
    
    static let shared = GitManager(defaults: .standard)
    
    private(set) var executables: [GitExecutable] = []
    private(set) var allowedFolders: [Location] = []
    private(set) var globalIgnoreFile: Location?
    
    
    // MARK: Private Properties
    
    private let defaults: UserDefaults
    
    private var executablePath: String?
    
    
    // MARK: Lifecycle
    
    private init(defaults: UserDefaults) {
        
        self.defaults = defaults
        self.executablePath = defaults[.gitExecutablePath]
        
        self.loadFolders()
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
    
    
    /// Finds the Git executables installed with the developer tools.
    func findExecutables() async {
        
        let executables = await GitExecutable.installed()
        
        // -> The executables found can be incomplete when the task is canceled.
        guard !Task.isCancelled else { return }
        
        self.executables = executables
    }
    
    
    /// Allows the app to read Git repositories in the given folder from now on.
    ///
    /// - Parameters:
    ///   - url: The folder URL the user selected.
    /// - Throws: An error if the bookmark cannot be created.
    func addFolder(at url: URL) throws {
        
        let bookmarkData = try Self.bookmarkData(for: url)
        var isStale = false
        let scopedURL = try URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, bookmarkDataIsStale: &isStale)
        let folder = Location(securityScopedURL: scopedURL)
        
        self.defaults[.gitFolderBookmarks][folder.lastKnownPath] = bookmarkData
        
        self.allowedFolders.removeAll { $0.id == folder.id }
        self.allowedFolders.append(folder)
        self.allowedFolders.sort { $0.lastKnownPath.localizedStandardCompare($1.lastKnownPath) == .orderedAscending }
    }
    
    
    /// Stops reading Git repositories in the given folders.
    ///
    /// - Parameters:
    ///   - ids: The identifiers of the folders to remove.
    func removeFolders(ids: Set<Location.ID>) {
        
        for id in ids {
            self.defaults[.gitFolderBookmarks][id] = nil
        }
        self.allowedFolders.removeAll { ids.contains($0.id) }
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
        
        let bookmarkData = try Self.bookmarkData(for: url)
        var isStale = false
        let scopedURL = try URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, bookmarkDataIsStale: &isStale)
        
        self.defaults[.gitGlobalIgnoreFileBookmark] = bookmarkData
        self.globalIgnoreFile = Location(securityScopedURL: scopedURL)
    }
    
    
    /// Reads the contents of the given file stored in its Git repository.
    ///
    /// - Parameters:
    ///   - fileURL: The location of the file.
    /// - Returns: The contents, or `nil` if not available.
    func revisions(of fileURL: URL) async -> GitFileRevisions? {
        
        guard let executable else { return nil }
        
        return await Self.read(in: fileURL.deletingLastPathComponent(), scopeURLs: self.scopeURLs(for: fileURL)) {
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
        
        // -> Without the file the user chose, the one in the user's Git settings is available if the home folder is allowed to read.
        let ignoreFileURL = self.globalIgnoreFile?.securityScopedURL
        let homeScopeURLs = (ignoreFileURL == nil) ? self.scopeURLs(for: URL.userHomeDirectory.appending(component: ".gitconfig")) : []
        let scopeURLs = self.scopeURLs(for: directoryURL) + homeScopeURLs + [ignoreFileURL].compactMap(\.self)
        let ignoreFile: GitGlobalIgnoreFile? = if let ignoreFileURL {
            .file(ignoreFileURL)
        } else if !homeScopeURLs.isEmpty {
            .userSettings(homeDirectoryURL: .userHomeDirectory)
        } else {
            nil
        }
        
        return await Self.read(in: directoryURL, scopeURLs: scopeURLs) {
            try await executable.workingTreeStatus(in: directoryURL, globalIgnoreFile: ignoreFile)
        }
    }
    
    
    /// Resolves the stored bookmarks again if any of the folders or the file was not found.
    func resolveMissingLocations() {
        
        if self.allowedFolders.contains(where: { $0.securityScopedURL == nil }) {
            self.loadFolders()
        }
        if let file = self.globalIgnoreFile, file.securityScopedURL == nil {
            self.loadGlobalIgnoreFile()
        }
    }
    
    
    // MARK: Private Methods
    
    /// Resolves the stored bookmarks.
    private func loadFolders() {
        
        var bookmarks = self.defaults[.gitFolderBookmarks]
        var folders: [Location] = []
        
        for (path, bookmarkData) in bookmarks {
            var isStale = false
            // -> Resolving at launch must neither wait for a volume nor ask the user to connect to a server.
            guard let url = try? URL(resolvingBookmarkData: bookmarkData, options: [.withSecurityScope, .withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale) else {
                folders.append(Location(lastKnownPath: path))
                continue
            }
            
            let folder = Location(securityScopedURL: url)
            if isStale || folder.lastKnownPath != path {
                bookmarks[path] = nil
                bookmarks[folder.lastKnownPath] = (try? Self.bookmarkData(for: url)) ?? bookmarkData
            }
            folders.append(folder)
        }
        
        if bookmarks != self.defaults[.gitFolderBookmarks] {
            self.defaults[.gitFolderBookmarks] = bookmarks
        }
        self.allowedFolders = folders.sorted { $0.lastKnownPath.localizedStandardCompare($1.lastKnownPath) == .orderedAscending }
    }
    
    
    /// Resolves the stored bookmark of the file that lists the files for Git to ignore.
    private func loadGlobalIgnoreFile() {
        
        guard let bookmarkData = self.defaults[.gitGlobalIgnoreFileBookmark] else { return }
        
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmarkData, options: [.withSecurityScope, .withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale) else {
            // -> The path stored in the bookmark lets the user know which file is missing.
            if let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmarkData)?.path {
                self.globalIgnoreFile = Location(lastKnownPath: path)
            } else {
                self.defaults[.gitGlobalIgnoreFileBookmark] = nil
            }
            return
        }
        
        if isStale, let bookmarkData = try? Self.bookmarkData(for: url) {
            self.defaults[.gitGlobalIgnoreFileBookmark] = bookmarkData
        }
        self.globalIgnoreFile = Location(securityScopedURL: url)
    }
    
    
    /// Creates a bookmark to read the given item across launches.
    ///
    /// - Parameters:
    ///   - url: The URL of the file or folder that the app currently has permission to access.
    /// - Returns: The bookmark data.
    private static func bookmarkData(for url: URL) throws -> Data {
        
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        
        return try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
    }
    
    
    /// Returns the security-scoped URLs of the folders that contain the given item.
    ///
    /// - Parameters:
    ///   - url: The location of an item in a working tree.
    /// - Returns: The security-scoped URLs.
    private func scopeURLs(for url: URL) -> [URL] {
        
        self.allowedFolders
            .compactMap(\.securityScopedURL)
            .filter { $0.isAncestor(of: url) }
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


private extension GitManager.Location {
    
    /// Creates a location with the given security-scoped URL.
    ///
    /// - Parameters:
    ///   - url: The security-scoped URL of the file or folder.
    init(securityScopedURL url: URL) {
        
        let path = url.path(percentEncoded: false)
        
        self.lastKnownPath = (path.count > 1 && path.hasSuffix("/")) ? String(path.dropLast()) : path
        self.securityScopedURL = url
    }
}
