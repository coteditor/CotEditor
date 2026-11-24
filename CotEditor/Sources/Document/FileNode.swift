//
//  FileNode.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2024-05-01.
//
//  ---------------------------------------------------------------------------
//
//  © 2024-2026 1024jp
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
import OSLog
import DocumentFile
import StringUtils
import URLUtils

final class FileNode {
    
    struct FilterState {
        
        var isMatched: Bool
        var matchedRange: NSRange?
        var hasMatchedDescendant: Bool
    }
    
    
    private(set) var file: File
    private(set) weak var parent: FileNode?
    private(set) var filterState: FilterState?
    
    private var cachedChildren: [FileNode]?
    
    
    /// Initializes a file node instance.
    ///
    /// - Parameters:
    ///   - file: The file metadata.
    ///   - parent: The parent node in the tree, or `nil` if this is a root node.
    init(file: File, parent: FileNode? = nil) {
        
        self.file = file
        self.parent = parent
    }
    
    
    /// The chain of the parents to the root node from the nearest.
    var parents: [FileNode] {
        
        if let parent {
            Array(sequence(first: parent, next: \.parent))
        } else {
            []
        }
    }
    
    
    /// The path from the root node, which is empty for the root node itself.
    var pathFromRoot: String {
        
        ([self] + self.parents)
            .dropLast()
            .reversed()
            .map(\.file.name)
            .joined(separator: "/")
    }
    
    
    /// Whether the file can be renamed.
    var isRenamable: Bool {
        
        self.parent?.file.isWritable == true && !self.file.isUserImmutable
    }
    
    
    /// Whether the file can be moved to another folder or the Trash.
    var isMovable: Bool {
        
        // -> Moving a folder to another folder requires the write permission of the folder itself.
        self.isRenamable && (!self.file.isDirectory || self.file.isWritable)
    }
    
    
    /// The children of the node by reading them lazily.
    var children: [FileNode]? {
        
        if self.file.isDirectory, self.cachedChildren == nil {
            do {
                // read synchronously for the immediate return
                self.cachedChildren = try Self.readChildFiles(at: self.file.fileURL)
                    .map { FileNode(file: $0, parent: self) }
            } catch {
                Logger.app.error("Failed reading folder contents: \(error)")
            }
        }
        return self.cachedChildren
    }
    
    
    /// Returns the receiver’s children filtered according to the current filter and hidden-file setting.
    ///
    /// - Parameters:
    ///   - includesHiddenNodes: If `false` hidden files and folders are excluded.
    /// - Returns: An array of `FileNode`, or `nil` if no children are available.
    func filteredChildren(includesHiddenNodes: Bool) -> [FileNode]? {
        
        let children = includesHiddenNodes
            ? self.children
            : self.children?.filter { !$0.file.isHidden }
        
        guard
            let children, !children.isEmpty,
            self.filterState != nil
        else { return children }
        
        // -> A matched folder shows all its children but the ones excluded from the filter.
        guard !sequence(first: self, next: \.parent).contains(where: { $0.filterState?.isMatched == true }) else {
            return children.filter { $0.filterState != nil }
        }
        
        return children.filter { $0.filterState.map { $0.isMatched || $0.hasMatchedDescendant } ?? false }
    }
    
    
    /// The sort order for display.
    private nonisolated static let sortOrder: [KeyPathComparator<FileNode>] = [
        KeyPathComparator(\.file.isFolder, comparator: BoolComparator()),
        KeyPathComparator(\.file.name, comparator: .localizedStandard),
    ]
    
    /// The sort order for display.
    private nonisolated static let fileSortOrder: [KeyPathComparator<File>] = [
        KeyPathComparator(\.isFolder, comparator: BoolComparator()),
        KeyPathComparator(\.name, comparator: .localizedStandard),
    ]
    
    
    /// Determines whether a filename should be accepted.
    ///
    /// - Parameter filename: The name of the file to evaluate.
    /// - Returns: `true` if the file should be accepted.
    private nonisolated static func accepts(filename: String) -> Bool {
        
        ![".DS_Store", ".git"].contains(filename)
    }
    
    
    /// Reads and returns the immediate child files for the given directory URL.
    ///
    /// - Parameters:
    ///   - fileURL: The directory URL whose contents should be read.
    /// - Returns: An array of `File` objects representing the accepted child items, sorted for display.
    /// - Throws: An error if reading the directory contents or initializing `File` metadata fails.
    private nonisolated static func readChildFiles(at fileURL: URL) throws -> [File] {
        
        try FileManager.default
            .contentsOfDirectory(at: fileURL, includingPropertiesForKeys: Array(File.metadataResourceKeys))
            .filter { Self.accepts(filename: $0.lastPathComponent) }
            .map { try File(at: $0) }
            .sorted(using: Self.fileSortOrder)
    }
}


extension FileNode: Hashable {
    
    static func == (lhs: FileNode, rhs: FileNode) -> Bool {
        
        lhs === rhs
    }
    
    
    func hash(into hasher: inout Hasher) {
        
        hasher.combine(ObjectIdentifier(self))
    }
}


extension FileNode {
    
    struct IdentityKey: Hashable {
        
        var isDirectory: Bool
        var name: String
        var isWritable: Bool
        var parentNames: [String]
    }
    
    
    /// A semantic key used to match recreated nodes in UI operations.
    var identityKey: IdentityKey {
        
        IdentityKey(isDirectory: self.file.isDirectory,
                    name: self.file.name,
                    isWritable: self.file.isWritable,
                    parentNames: self.parents.map(\.file.name))
    }
}


extension FileNode: CustomDebugStringConvertible {
    
    var debugDescription: String {
        
        "\(type(of: self))(name: \(self.file.name), isDirectory: \(self.file.isDirectory))"
    }
}


extension FileNode {
    
    /// Finds the node at the given `fileURL` in the node tree.
    ///
    ///  - Note: This method recursively reads child directories on storage during finding the node if the `inCache` flag is `false`.
    ///
    /// - Parameters:
    ///   - fileURL: The file URL to find.
    ///   - inCache: If `true`, checks only cached children.
    /// - Returns: The file node found.
    func node(at fileURL: URL, inCache: Bool = false) -> FileNode? {
        
        let fileURL = fileURL.standardizedFileURL
        
        if fileURL == self.file.fileURL { return self }
        
        guard
            let children = inCache ? self.cachedChildren : self.children,
            self.file.fileURL.isAncestor(of: fileURL)
        else { return nil }
        
        if let node = children.first(where: { $0.file.fileURL == fileURL }) {
            return node
        }
        
        guard let child = children.first(where: { $0.file.isDirectory && $0.file.fileURL.isAncestor(of: fileURL) }) else { return nil }
        
        return child.node(at: fileURL, inCache: inCache)
    }
    
    
    /// Synchronizes the file node tree with changes at a given file URL.
    ///
    /// This method traverses the node tree recursively to locate the node corresponding to the specified `fileURL`,
    /// updating the cached children as needed to reflect changes in the file system.
    ///
    /// - Parameter fileURL: The file URL where a change occurred.
    /// - Returns: The node updated, or `nil` if the tree did not change.
    func invalidateChildren(at fileURL: URL) -> FileNode? {
        
        let filename = fileURL.lastPathComponent
        
        guard
            Self.accepts(filename: filename),
            self.file.isDirectory,
            let children = self.cachedChildren
        else { return nil }
        
        guard fileURL.deletingLastPathComponent() == self.file.fileURL else {
            let path = fileURL.path(percentEncoded: false)
            
            return children
                // skip the folders that cannot contain the fileURL not to traverse the whole cache
                .filter { $0.cachedChildren != nil && path.utf8.starts(with: $0.file.fileURL.path(percentEncoded: false).utf8) }
                .compactMap { $0.invalidateChildren(at: fileURL) }
                .first
        }
        
        // compare the name, as the old name of a case-only renaming is also reachable on case-insensitive volumes
        if (try? fileURL.resourceValues(forKeys: [.nameKey]).name) == filename {
            let file: File
            do {
                file = try File(at: fileURL)
            } catch {
                Logger.app.error("Failed reading file metadata: \(error)")
                return self
            }
            
            // -> Find by name, as the URL has a trailing slash only while the item is a folder.
            if let child = children.first(where: { $0.file.name == filename }) {
                if child.file.isDirectory != file.isDirectory || child.file.isAlias != file.isAlias || child.file.kind != file.kind {
                    child.removeFromParent()
                    self.addNode(FileNode(file: file, parent: self))
                    return self
                }
                
                guard child.file != file else { return nil }
                
                child.file = file
                return child
                
            } else {
                // -> The fileURL is added.
                self.addNode(FileNode(file: file, parent: self))
                return self
            }
            
        } else {
            if let index = children.firstIndex(where: { $0.file.name == filename }) {
                // -> The file is deleted.
                self.cachedChildren?.remove(at: index)
                return self
                
            } else {
                // -> The change has probably been already processed by this app.
                return nil
            }
        }
    }
    
    
    /// Updates the related properties by assuming the receiver is moved to the given `fileURL`.
    ///
    /// - Parameter fileURL: The new file URL.
    func move(to fileURL: URL) {
        
        self.file.name = fileURL.lastPathComponent
        self.file.fileURL = fileURL.standardizedFileURL
        self.file.invalidateKind()
        self.file.isHidden = (try? self.file.fileURL.resourceValues(forKeys: [.isHiddenKey]).isHidden) ?? self.file.name.starts(with: ".")
        
        self.moveChildren(to: self.file.fileURL)
    }
    
    
    /// Renames and updates related properties.
    ///
    /// - Parameter newName: The new name to change.
    func rename(with newName: String) {
        
        assert(!newName.isEmpty)
        
        self.file.name = newName
        self.file.fileURL = self.file.fileURL.deletingLastPathComponent()
            .appending(path: newName, directoryHint: self.file.isDirectory ? .isDirectory : .notDirectory)
        self.file.invalidateKind()
        self.file.isHidden = (try? self.file.fileURL.resourceValues(forKeys: [.isHiddenKey]).isHidden) ?? newName.starts(with: ".")
        self.moveChildren(to: self.file.fileURL)
        
        self.parent?.cachedChildren?.sort(using: Self.sortOrder)
    }
    
    
    /// Moves to a new node.
    ///
    /// - Parameters:
    ///   - parent: The new parent node.
    ///   - fileURL: The destination file URL after moving.
    func move(to parent: FileNode, fileURL: URL) {
        
        assert(parent.file.isDirectory)
        
        self.removeFromParent()
        
        self.parent = parent
        self.move(to: fileURL)
        parent.addNode(self)
    }
    
    
    /// Adds a node at the receiver by keeping the sort order.
    ///
    /// - Parameter node: The file node to add.
    func addNode(_ node: FileNode) {
        
        assert(self.file.isDirectory)
        
        guard let index = self.cachedChildren?.partitioningIndex(where: { Self.sortOrder.compare($0, node) == .orderedDescending }) else { return }
        
        self.cachedChildren?.insert(node, at: index)
    }
    
    
    /// Removes the receiver from the node tree.
    func removeFromParent() {
        
        self.parent?.cachedChildren?.removeFirst(element: self)
    }
    
    
    /// Updates this node’s filter state based on a search string and whether any descendant matched.
    ///
    /// - Parameters:
    ///   - searchString: The text to search for within the file name, or an empty string to match any name.
    ///   - hasMatchedDescendant: `true` if any descendant of this node matched the search string; otherwise, `false`.
    /// - Returns: `true` if this node’s name directly matches `searchString`; otherwise, `false`.
    @discardableResult func updateFilter(with searchString: String, hasMatchedDescendant: Bool) -> Bool {
        
        var match: NSRange = (self.parent == nil)
            ? .notFound
            : (self.file.name as NSString).range(of: searchString, options: .caseInsensitive)
        // workaround the issue that combining marks can be found as an empty range (2026-11, macOS 27.2, FB25611882)
        if !match.isNotFound && match.isEmpty {
            match = (self.file.name as NSString).range(of: searchString, options: .literal)
        }
        let isMatched = (self.parent != nil) && (searchString.isEmpty || !match.isNotFound)
        
        self.filterState = FilterState(isMatched: isMatched,
                                       matchedRange: match.isNotFound ? nil : match,
                                       hasMatchedDescendant: hasMatchedDescendant)
        
        return isMatched
    }
    
    
    /// Recursively searches the receiver and its descendants for names matching the given string.
    ///
    /// - Note: This method updates the `filterState` property of each visited node.
    ///
    /// - Parameters:
    ///   - searchString: The text to search for within the file name, or an empty string to match any name.
    ///   - includesHiddenFiles: If `true`, includes hidden files and folders in the search.
    ///   - isIncluded: A closure that returns whether to search the given node and its descendants.
    /// - Returns: An array of nodes that match the search string within this subtree.
    /// - Throws: `CancellationError`.
    @discardableResult func filter(with searchString: String, includesHiddenFiles: Bool, isIncluded: (FileNode) -> Bool = { _ in true }) async throws(CancellationError) -> [FileNode] {
        
        guard !Task.isCancelled else { throw CancellationError() }
        
        var matchedDescendants: [FileNode] = []
        if self.file.isDirectory {
            // async read files in background
            if self.cachedChildren == nil {
                do {
                    let files: [File] = try await { @concurrent [fileURL = self.file.fileURL] () async throws in
                        try Self.readChildFiles(at: fileURL)
                    }()
                    
                    // keep the children if already read synchronously during the await
                    if self.cachedChildren == nil {
                        self.cachedChildren = files.map { FileNode(file: $0, parent: self) }
                    }
                } catch {
                    Logger.app.error("Failed reading folder contents: \(error)")
                }
            }
            
            if let children = self.cachedChildren {
                for child in children where includesHiddenFiles || !child.file.isHidden {
                    guard isIncluded(child) else {
                        child.removeFilterStates()
                        continue
                    }
                    
                    matchedDescendants += try await child.filter(with: searchString, includesHiddenFiles: includesHiddenFiles, isIncluded: isIncluded)
                }
            }
        }
        
        let isMatched = self.updateFilter(with: searchString, hasMatchedDescendant: !matchedDescendants.isEmpty)
        
        return isMatched ? ([self] + matchedDescendants) : matchedDescendants
    }
    
    
    /// Recursively sets `nil` to `filterState` of the receiver and its descendants.
    func removeFilterStates() {
        
        self.filterState = nil
        self.cachedChildren?.forEach {
            $0.removeFilterStates()
        }
    }
    
    
    /// Recursively moves cached children to the file URL by just changing `fileURL`.
    ///
    /// - Parameter fileURL: The file URL where the children are placed.
    private func moveChildren(to fileURL: URL) {
        
        guard let children = self.cachedChildren else { return }
        
        for child in children {
            child.file.fileURL = fileURL.appending(component: child.file.name, directoryHint: child.file.isDirectory ? .isDirectory : .notDirectory)
            child.moveChildren(to: child.file.fileURL)
        }
    }
}
