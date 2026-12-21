//
//  FindProgressView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2014-06-07.
//
//  ---------------------------------------------------------------------------
//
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

import SwiftUI
import TextFind

struct FindProgressView: View {
    
    @Environment(\.dismiss) private var dismiss
    
    @State private var progress: FindProgress
    private var action: TextFind.Action
    private var titleResource: LocalizedStringResource
    
    @State private var description: LocalizedStringResource?
    
    
    // MARK: View
    
    /// Initializes a view from a storyboard with given progress instance.
    ///
    /// - Parameters:
    ///   - titleResource: Text resource for the progress view's localized title that describes the task in progress.
    ///   - progress: The progress instance to indicate.
    ///   - action: The find action type for count results in the description.
    init(_ titleResource: LocalizedStringResource, progress: FindProgress, action: TextFind.Action) {
        
        assert(!progress.state.isTerminated)
        
        self.progress = progress
        self.action = action
        self.titleResource = titleResource
    }
    
    
    var body: some View {
        
        HStack {
            ProgressView(value: self.progress.fractionCompleted) {
                Text(self.titleResource)
            } currentValueLabel: {
                if let description {
                    Text(description)
                }
            }
            
            Button(role: .cancel) {
                self.progress.cancel()
            }
            .symbolVariant(.circle.fill)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
        .task {
            // periodically updates the current value label
            while !Task.isCancelled, !self.progress.state.isTerminated {
                self.updateDescription()
                try? await Task.sleep(for: .milliseconds(100), tolerance: .milliseconds(100))
            }
        }
        .onChange(of: self.progress.state) { _, newValue in
            switch newValue {
                case .processing:
                    break
                case .finished:
                    self.updateDescription()
                    self.dismiss()
                case .cancelled:
                    self.dismiss()
            }
        }
        .frame(width: 220)
    }
    
    
    // MARK: Private Methods
    
    /// Updates the current value label.
    private func updateDescription() {
        
        self.description = self.action.processMessage(self.progress.count)
    }
}


private extension TextFind.Action {
    
    /// The formatted result message.
    ///
    /// - Parameter count: The number of processed items.
    /// - Returns: The formatted string.
    func processMessage(_ count: Int) -> LocalizedStringResource {
        
        switch self {
            case _ where count == 0:
                .init("Searching in text…", table: "TextFind",
                      comment: "progress message")
            case .find:
                .init("\(count) matches found.", table: "TextFind",
                      comment: "progress report in find progress dialog")
            case .replace:
                .init("\(count) matches replaced.", table: "TextFind",
                      comment: "progress report in find progress dialog")
        }
    }
}


// MARK: - Preview

#Preview {
    let progress = FindProgress(scope: 0..<100)
    progress.updateCompletedUnit(to: 30)
    
    return FindProgressView("Label", progress: progress, action: .find)
        .scenePadding()
}
