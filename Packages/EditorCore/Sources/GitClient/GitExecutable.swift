//
//  GitExecutable.swift
//  GitClient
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

public import Foundation
import Synchronization

public struct GitExecutable: Equatable, Hashable, Sendable {
    
    public var url: URL
    public var version: String
    
    
    /// The name of the developer tools that contain the executable.
    public var toolName: String {
        
        self.url.pathComponents
            .first { $0.hasSuffix(".app") }
            .map { String($0.dropLast(4)) } ?? "Command Line Tools"
    }
    
    
    /// Finds the Git executables in Xcode and Command Line Tools.
    ///
    /// - Returns: The executables, of which the first is the one in the active developer directory.
    public static func installed() async -> [GitExecutable] {
        
        let applicationsURL = URL(filePath: "/Applications")
        let xcodeURLs = (try? FileManager.default.contentsOfDirectory(at: applicationsURL, includingPropertiesForKeys: nil))?
            .filter { $0.lastPathComponent.hasPrefix("Xcode") && $0.pathExtension == "app" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { $0.appending(path: "Contents/Developer") } ?? []
        let directoryURLs = xcodeURLs + [URL(filePath: "/Library/Developer/CommandLineTools")]
        
        var executables: [GitExecutable] = []
        for directoryURL in directoryURLs {
            // -> Xcode can also be reached through a symbolic link, such as the one a version manager makes.
            let url = directoryURL.appending(path: "usr/bin/git").resolvingSymlinksInPath()
            
            guard
                !executables.contains(where: { $0.url == url }),
                let executable = await GitExecutable(url: url)
            else { continue }
            
            executables.append(executable)
        }
        
        // -> Asking the active directory only when any developer tools exist avoids any chance of the install dialog.
        if !executables.isEmpty,
           let output = try? await Self.run(URL(filePath: "/usr/bin/xcode-select"), arguments: ["--print-path"]),
           output.status == 0,
           let path = String(bytes: output.data, encoding: .utf8)?.trimmingCharacters(in: .newlines)
        {
            let activeURL = URL(filePath: path).appending(path: "usr/bin/git").resolvingSymlinksInPath()
            if let index = executables.firstIndex(where: { $0.url == activeURL }) {
                executables.insert(executables.remove(at: index), at: 0)
            }
        }
        
        return executables
    }
    
    
    // MARK: Internal Methods
    
    /// Runs Git in the given directory.
    ///
    /// - Parameters:
    ///   - arguments: The command arguments.
    ///   - input: The data to pass to the standard input.
    ///   - directoryURL: The working directory.
    ///   - homeDirectoryURL: The user's home directory to read the user's Git settings in, or `nil` not to read them.
    /// - Returns: The termination status and the standard output.
    func run(_ arguments: [String], input: Data = Data(), in directoryURL: URL, homeDirectoryURL: URL? = nil) async throws -> (status: Int32, data: Data) {
        
        // -> The file system monitor a repository sets can be any command, and it also writes into the repository.
        try await Self.run(self.url, arguments: ["-c", "core.fsmonitor=false"] + arguments, input: input, directoryURL: directoryURL, homeDirectoryURL: homeDirectoryURL)
    }
    
    
    /// Extracts the version number from the output of `git --version`.
    ///
    /// - Parameters:
    ///   - output: The output, such as `git version 2.54.0 (Apple Git-157)`.
    /// - Returns: The version number, or `nil` if not found.
    static func version(in output: String) -> String? {
        
        let fields = output.split(whereSeparator: \.isWhitespace)
        
        guard fields.starts(with: ["git", "version"]), fields.count > 2 else { return nil }
        
        return String(fields[2])
    }
    
    
    // MARK: Private Methods
    
    /// Runs an executable and waits for its termination.
    ///
    /// - Parameters:
    ///   - url: The location of the executable file.
    ///   - arguments: The command arguments.
    ///   - input: The data to pass to the standard input.
    ///   - directoryURL: The working directory, or `nil` to inherit the current one.
    ///   - homeDirectoryURL: The user's home directory to read the user's Git settings in, or `nil` not to read them.
    /// - Returns: The termination status and the standard output.
    /// - Throws: `CancellationError` if the task is canceled, or an error if the executable cannot run.
    private static func run(_ url: URL, arguments: [String], input: Data = Data(), directoryURL: URL? = nil, homeDirectoryURL: URL? = nil) async throws -> (status: Int32, data: Data) {
        
        let launch = Mutex((process: Process?.none, isCancelled: false))
        
        return try await withTaskCancellationHandler {
            // -> Waiting for the process must not block the cooperative thread pool.
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global().async {
                    continuation.resume(with: Result {
                        try Self.runAndWait(url, arguments: arguments, input: input, directoryURL: directoryURL, homeDirectoryURL: homeDirectoryURL, launch: launch)
                    })
                }
            }
        } onCancel: {
            // -> Git can wait forever, for example, to read a FIFO in the settings.
            launch.withLock { state in
                state.isCancelled = true
                state.process?.terminate()
            }
        }
    }
    
    
    /// Runs an executable and blocks the current thread until its termination.
    ///
    /// - Parameters:
    ///   - url: The location of the executable file.
    ///   - arguments: The command arguments.
    ///   - input: The data to pass to the standard input.
    ///   - directoryURL: The working directory, or `nil` to inherit the current one.
    ///   - homeDirectoryURL: The user's home directory to read the user's Git settings in, or `nil` not to read them.
    ///   - launch: The process while it runs and whether the task is canceled, which the cancellation handler shares.
    /// - Returns: The termination status and the standard output.
    /// - Throws: `CancellationError` if the task is canceled, or an error if the executable cannot run.
    private static func runAndWait(_ url: URL, arguments: [String], input: Data, directoryURL: URL?, homeDirectoryURL: URL?, launch: borrowing Mutex<(process: Process?, isCancelled: Bool)>) throws -> (status: Int32, data: Data) {
        
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        
        let process = Process()
        process.executableURL = url
        process.arguments = arguments
        process.currentDirectoryURL = directoryURL
        // -> Fetching the objects a repository lacks would run the command or connect to the server the repository sets.
        var environment = [
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_OPTIONAL_LOCKS": "0",
            "GIT_NO_LAZY_FETCH": "1",
            "GIT_ALLOW_PROTOCOL": "",
        ]
        if let homeDirectoryURL {
            environment["HOME"] = homeDirectoryURL.path(percentEncoded: false)
        } else {
            // let Git expand `~` in the repository's settings to an empty folder
            environment["HOME"] = "/var/empty"
            environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
        }
        process.environment = environment
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice
        
        // -> Writing to the process that has already exited must fail instead of raising SIGPIPE.
        _ = fcntl(inputPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        
        // -> A process cannot be terminated before it launches.
        try launch.withLock { state in
            guard !state.isCancelled else { throw CancellationError() }
            
            try process.run()
            state.process = process
        }
        
        try? inputPipe.fileHandleForWriting.write(contentsOf: input)
        try? inputPipe.fileHandleForWriting.close()
        
        let data = try outputPipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        
        let isCancelled = launch.withLock { state in
            state.process = nil
            return state.isCancelled
        }
        
        guard !isCancelled else { throw CancellationError() }
        
        return (process.terminationStatus, data)
    }
}


public extension GitExecutable {
    
    /// Validates the executable file at the given URL by asking its version.
    ///
    /// - Parameters:
    ///   - url: The location of the executable file.
    init?(url: URL) async {
        
        guard
            FileManager.default.isExecutableFile(atPath: url.path(percentEncoded: false)),
            let output = try? await Self.run(url, arguments: ["--version"]),
            output.status == 0,
            let version = String(bytes: output.data, encoding: .utf8).flatMap(Self.version(in:))
        else { return nil }
        
        self.url = url
        self.version = version
    }
}
