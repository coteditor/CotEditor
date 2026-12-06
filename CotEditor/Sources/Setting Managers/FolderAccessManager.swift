//
//  FolderAccessManager.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-11-28.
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
import URLUtils

struct SecurityScopedLocation: Identifiable, Equatable, Hashable {
    
    var lastKnownPath: String
    var securityScopedURL: URL?
    
    var id: String  { self.lastKnownPath }
}


@MainActor @Observable final class FolderAccessManager {
    
    // MARK: Public Properties
    
    static let shared = FolderAccessManager(defaults: .standard)
    
    private(set) var allowedFolders: [SecurityScopedLocation] = []
    
    
    // MARK: Private Properties
    
    private let defaults: UserDefaults
    
    
    // MARK: Lifecycle
    
    private init(defaults: UserDefaults) {
        
        self.defaults = defaults
        
        self.loadFolders()
    }
    
    
    // MARK: Public Methods
    
    /// Allows the app to read the files in the given folder from now on.
    ///
    /// - Parameters:
    ///   - url: The folder URL the user selected.
    /// - Throws: An error if the bookmark cannot be created.
    func addFolder(at url: URL) throws {
        
        let (folder, bookmarkData) = try SecurityScopedLocation.makeBookmark(for: url)
        
        self.defaults[.folderAccessBookmarks][folder.lastKnownPath] = bookmarkData
        
        self.allowedFolders.removeAll { $0.id == folder.id }
        self.allowedFolders.append(folder)
        self.allowedFolders.sort { $0.lastKnownPath.localizedStandardCompare($1.lastKnownPath) == .orderedAscending }
    }
    
    
    /// Stops reading the files in the given folders.
    ///
    /// - Parameters:
    ///   - ids: The identifiers of the folders to remove.
    func removeFolders(ids: Set<SecurityScopedLocation.ID>) {
        
        for id in ids {
            self.defaults[.folderAccessBookmarks][id] = nil
        }
        self.allowedFolders.removeAll { ids.contains($0.id) }
    }
    
    
    /// Resolves the stored bookmarks again if any of the folders was not found.
    func resolveMissingFolders() {
        
        guard self.allowedFolders.contains(where: { $0.securityScopedURL == nil }) else { return }
        
        self.loadFolders()
    }
    
    
    /// Returns the security-scoped URLs of the folders that contain the given item.
    ///
    /// - Parameters:
    ///   - url: The location of an item.
    /// - Returns: The security-scoped URLs.
    func scopeURLs(for url: URL) -> [URL] {
        
        self.allowedFolders
            .compactMap(\.securityScopedURL)
            .filter { $0.isAncestor(of: url) }
    }
    
    
    // MARK: Private Methods
    
    /// Resolves the stored bookmarks.
    private func loadFolders() {
        
        var bookmarks = self.defaults[.folderAccessBookmarks]
        var folders: [SecurityScopedLocation] = []
        
        for (path, bookmarkData) in bookmarks {
            guard let resolved = SecurityScopedLocation.resolveBookmark(bookmarkData) else {
                folders.append(SecurityScopedLocation(lastKnownPath: path))
                continue
            }
            
            if resolved.location.lastKnownPath != path || resolved.bookmarkData != bookmarkData {
                bookmarks[path] = nil
                bookmarks[resolved.location.lastKnownPath] = resolved.bookmarkData
            }
            folders.append(resolved.location)
        }
        
        if bookmarks != self.defaults[.folderAccessBookmarks] {
            self.defaults[.folderAccessBookmarks] = bookmarks
        }
        self.allowedFolders = folders.sorted { $0.lastKnownPath.localizedStandardCompare($1.lastKnownPath) == .orderedAscending }
    }
}


extension SecurityScopedLocation {
    
    /// Creates a location with the given security-scoped URL.
    ///
    /// - Parameters:
    ///   - url: The security-scoped URL of the file or folder.
    init(securityScopedURL url: URL) {
        
        let path = url.path(percentEncoded: false)
        
        self.lastKnownPath = (path.count > 1 && path.hasSuffix("/")) ? String(path.dropLast()) : path
        self.securityScopedURL = url
    }
    
    
    /// Creates a bookmark to read the given item across launches.
    ///
    /// - Parameters:
    ///   - url: The URL of the file or folder that the app currently has permission to access.
    /// - Returns: The location the bookmark refers to and the bookmark data.
    /// - Throws: An error if the bookmark cannot be created or resolved.
    static func makeBookmark(for url: URL) throws -> (location: Self, bookmarkData: Data) {
        
        let bookmarkData = try Self.bookmarkData(for: url)
        var isStale = false
        let scopedURL = try URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, bookmarkDataIsStale: &isStale)
        
        return (Self(securityScopedURL: scopedURL), bookmarkData)
    }
    
    
    /// Resolves the bookmark stored in the previous launches.
    ///
    /// - Parameters:
    ///   - bookmarkData: The bookmark data stored.
    /// - Returns: The location the bookmark refers to and the bookmark data renewed if stale, or `nil` if the item is not found.
    static func resolveBookmark(_ bookmarkData: Data) -> (location: Self, bookmarkData: Data)? {
        
        var isStale = false
        // -> Resolving at launch must neither wait for a volume nor ask the user to connect to a server.
        guard let url = try? URL(resolvingBookmarkData: bookmarkData, options: [.withSecurityScope, .withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale) else { return nil }
        
        let renewedData = isStale ? (try? Self.bookmarkData(for: url)) : nil
        
        return (Self(securityScopedURL: url), renewedData ?? bookmarkData)
    }
    
    
    /// Creates a bookmark to read the given item across launches.
    ///
    /// - Parameters:
    ///   - url: The URL of the file or folder that the app currently has permission to access.
    /// - Returns: The bookmark data.
    /// - Throws: An error if the bookmark cannot be created.
    private static func bookmarkData(for url: URL) throws -> Data {
        
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        
        return try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
    }
}
