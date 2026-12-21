//
//  GitWorkingTreeStatus.swift
//  GitClient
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

public import Foundation

public struct GitWorkingTreeStatus: Equatable, Sendable {
    
    public enum Mark: Sendable {
        
        case modified
        case added
        case renamed
        case untracked
        case conflicted
        case containsChanges
    }
    
    
    var statuses: [String: GitFileStatus]  // keyed by the path relative to the directory, which is empty for the directory itself
    private var foldersWithChanges: Set<String>
    private var ignoredPaths: Set<String>
    
    
    init(statuses: [String: GitFileStatus], ignoredPaths: Set<String> = []) {
        
        self.statuses = statuses
        self.ignoredPaths = ignoredPaths
        self.foldersWithChanges = statuses.reduce(into: .init()) { folders, item in
            guard item.value != .deleted else { return }
            
            // -> Unicode scalars find the slash also before a combining character, which a `Character` includes.
            var folder = item.key[...]
            while let index = folder.unicodeScalars.lastIndex(of: "/") {
                folder = folder[..<index]
                
                // -> The rest are already there when the folder is.
                guard folders.insert(String(folder)).inserted else { break }
            }
        }
    }
    
    
    /// Returns the mark to display for the item at the given path.
    ///
    /// - Parameters:
    ///   - path: The path relative to the directory.
    ///   - isDirectory: Whether the item is a folder.
    /// - Returns: The mark, or `nil` if the item has no changes.
    public func mark(forItemAt path: String, isDirectory: Bool) -> Mark? {
        
        if let mark = self.statuses[path].flatMap(Mark.init) {
            return mark
        }
        
        // -> Git reports a folder that is entirely untracked as a single item.
        var ancestor = path[...]
        while !ancestor.isEmpty {
            if !self.ignoredPaths.isEmpty, self.ignoredPaths.contains(String(ancestor)) { return nil }
            
            ancestor = ancestor[..<(ancestor.unicodeScalars.lastIndex(of: "/") ?? ancestor.startIndex)]
            
            if self.statuses[String(ancestor)] == .untracked {
                return .untracked
            }
        }
        
        return (isDirectory && self.foldersWithChanges.contains(path)) ? .containsChanges : nil
    }
}


public enum GitGlobalIgnoreFile: Sendable {
    
    case file(URL)
    case userSettings(homeDirectoryURL: URL)
}


public extension GitExecutable {
    
    /// Reads the statuses of the changed files in the given directory in a working tree.
    ///
    /// - Parameters:
    ///   - directoryURL: The location of a directory in a working tree.
    ///   - globalIgnoreFile: The file where the user lists the files to ignore in all repositories, if available.
    /// - Returns: The status, or `nil` if the directory is not in a working tree.
    func workingTreeStatus(in directoryURL: URL, globalIgnoreFile: GitGlobalIgnoreFile? = nil) async throws -> GitWorkingTreeStatus? {
        
        let prefixOutput = try await self.run(["rev-parse", "--show-prefix"], in: directoryURL)
        
        guard
            prefixOutput.status == 0,
            let prefix = String(bytes: prefixOutput.data.dropLast(), encoding: .utf8)
        else { return nil }
        
        // -> The filters a repository sets can be any commands, which Git runs to compare files.
        let filterOutput = try await self.run(["config", "-z", "--name-only", "--get-regexp", #"^filter\..*\.(clean|process)$"#], in: directoryURL)
        
        guard var options = GitFileStatus.filterOverrides(configOutput: filterOutput.data) else { return nil }
        
        let ignoreFilePath: String? = switch globalIgnoreFile {
            case .file(let url): url.path(percentEncoded: false)
            case .userSettings(let homeDirectoryURL): await self.globalIgnoreFilePath(homeDirectoryURL: homeDirectoryURL)
            case nil: nil
        }
        if let ignoreFilePath {
            options += ["-c", "core.excludesFile=\(ignoreFilePath)"]
        }
        
        // -> Looking into submodules would run the filters they set.
        // -> .DS_Store is usually in the user's own list of the files to ignore, which is not always available.
        let pathspec = ["--", ".", ":(exclude,glob)**/.DS_Store"]
        let arguments = ["status", "--porcelain=v2", "-z", "--ignore-submodules=dirty"] + pathspec
        let output = try await self.run(options + arguments, in: directoryURL)
        
        guard output.status == 0 else { return nil }
        
        let statuses = GitFileStatus.statuses(porcelainOutput: output.data, prefix: prefix)
        
        // -> Only an untracked folder ends with a slash in the NUL-delimited output.
        guard output.data.range(of: Data("/\0".utf8)) != nil else { return GitWorkingTreeStatus(statuses: statuses) }
        
        // -> List ignored items separately so Git can skip entire ignored folders.
        let ignoreArguments = ["ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--directory"] + pathspec
        let ignored = try await self.run(options + ignoreArguments, in: directoryURL)
        
        guard ignored.status == 0 else { return nil }
        
        let paths = ignored.data.split(separator: 0).lazy.compactMap { path in
            String(bytes: path.last == UInt8(ascii: "/") ? path.dropLast() : path, encoding: .utf8)
        }
        
        return GitWorkingTreeStatus(statuses: statuses, ignoredPaths: Set(paths))
    }
}


extension GitExecutable {
    
    /// Finds the file where the user lists the files to ignore in all repositories.
    ///
    /// - Parameters:
    ///   - homeDirectoryURL: The user's home directory, where the user's Git settings are.
    /// - Returns: The path to the file as Git takes it, which can be relative to the top of a working tree, and the file may not exist.
    func globalIgnoreFilePath(homeDirectoryURL: URL) async -> String {
        
        // -> Git doesn't follow the includes in the user's settings unless told when it reads only them.
        let output = try? await self.run(["config", "--global", "--includes", "--type=path", "--get", "core.excludesFile"], in: homeDirectoryURL, homeDirectoryURL: homeDirectoryURL)
        
        guard
            let output,
            output.status == 0,
            let path = String(bytes: output.data.dropLast(), encoding: .utf8),
            !path.isEmpty
        else { return homeDirectoryURL.appending(path: ".config/git/ignore").path(percentEncoded: false) }
        
        return path
    }
}


private extension GitWorkingTreeStatus.Mark {
    
    /// Creates the mark for a file with the given status.
    ///
    /// - Parameters:
    ///   - status: The status of the file.
    init?(_ status: GitFileStatus) {
        
        switch status {
            case .modified: self = .modified
            case .added: self = .added
            case .renamed: self = .renamed
            case .untracked: self = .untracked
            case .conflicted: self = .conflicted
            // -> A deleted file has no item to mark.
            case .deleted: return nil
        }
    }
}
