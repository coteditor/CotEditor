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
    
    struct Folder: Identifiable, Equatable {
        
        var lastKnownPath: String
        var securityScopedURL: URL?
        
        var id: String  { self.lastKnownPath }
    }
    
    
    // MARK: Public Properties
    
    static let shared = GitManager(defaults: .standard)
    
    private(set) var executables: [GitExecutable] = []
    private(set) var allowedFolders: [Folder] = []
    
    
    // MARK: Private Properties
    
    private let defaults: UserDefaults
    
    private var executablePath: String?
    
    
    // MARK: Lifecycle
    
    private init(defaults: UserDefaults) {
        
        self.defaults = defaults
        self.executablePath = defaults[.gitExecutablePath]
        
        self.loadFolders()
        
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
        let folder = Folder(securityScopedURL: scopedURL)
        
        self.defaults[.gitFolderBookmarks][folder.lastKnownPath] = bookmarkData
        
        self.allowedFolders.removeAll { $0.id == folder.id }
        self.allowedFolders.append(folder)
        self.allowedFolders.sort { $0.lastKnownPath.localizedStandardCompare($1.lastKnownPath) == .orderedAscending }
    }
    
    
    /// Stops reading Git repositories in the given folders.
    ///
    /// - Parameters:
    ///   - ids: The identifiers of the folders to remove.
    func removeFolders(ids: Set<Folder.ID>) {
        
        for id in ids {
            self.defaults[.gitFolderBookmarks][id] = nil
        }
        self.allowedFolders.removeAll { ids.contains($0.id) }
    }
    
    
    /// Reads the contents of the given file stored in its Git repository.
    ///
    /// - Parameters:
    ///   - fileURL: The location of the file.
    /// - Returns: The contents, or `nil` if not available.
    func revisions(of fileURL: URL) async -> GitFileRevisions? {
        
        guard let executable else { return nil }
        
        let scopeURLs = self.allowedFolders
            .compactMap(\.securityScopedURL)
            .filter { $0.isAncestor(of: fileURL) }
        
        return await Self.revisions(of: fileURL, executable: executable, scopeURLs: scopeURLs)
    }
    
    
    // MARK: Private Methods
    
    /// Resolves the stored bookmarks.
    private func loadFolders() {
        
        var bookmarks = self.defaults[.gitFolderBookmarks]
        var folders: [Folder] = []
        
        for (path, bookmarkData) in bookmarks {
            var isStale = false
            // -> Resolving at launch must neither wait for a volume nor ask the user to connect to a server.
            guard let url = try? URL(resolvingBookmarkData: bookmarkData, options: [.withSecurityScope, .withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale) else {
                folders.append(Folder(lastKnownPath: path))
                continue
            }
            
            let folder = Folder(securityScopedURL: url)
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
    
    
    /// Creates a bookmark to read the given folder across launches.
    ///
    /// - Parameters:
    ///   - url: The folder URL that the app currently has permission to access.
    /// - Returns: The bookmark data.
    private static func bookmarkData(for url: URL) throws -> Data {
        
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        
        return try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
    }
    
    
    /// Reads the contents of the given file stored in its Git repository by accessing the given folders.
    ///
    /// - Parameters:
    ///   - fileURL: The location of the file.
    ///   - executable: The Git executable to run.
    ///   - scopeURLs: The security-scoped URLs of the folders to access.
    /// - Returns: The contents, or `nil` if not available.
    @concurrent private static func revisions(of fileURL: URL, executable: GitExecutable, scopeURLs: [URL]) async -> GitFileRevisions? {
        
        let accessingURLs = scopeURLs.filter { $0.startAccessingSecurityScopedResource() }
        defer {
            for url in accessingURLs {
                url.stopAccessingSecurityScopedResource()
            }
        }
        
        // -> Git cannot read the repository where the sandbox doesn't allow.
        guard (try? fileURL.deletingLastPathComponent().isReadable) == true else { return nil }
        
        return try? await executable.revisions(of: fileURL)
    }
}


private extension GitManager.Folder {
    
    /// Creates a folder with the given security-scoped URL.
    ///
    /// - Parameters:
    ///   - url: The security-scoped URL of the folder.
    init(securityScopedURL url: URL) {
        
        let path = url.path(percentEncoded: false)
        
        self.lastKnownPath = (path.count > 1 && path.hasSuffix("/")) ? String(path.dropLast()) : path
        self.securityScopedURL = url
    }
}
