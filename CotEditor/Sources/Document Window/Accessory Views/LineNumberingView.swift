//
//  LineNumberingView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-12-11.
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

import SwiftUI
import StringUtils
import TextEditing

struct LineNumberingView: View {
    
    @Environment(\.dismiss) private var dismiss
    
    @Namespace private var accessibility
    
    private var sampleLine: String
    private var sampleRange: NSRange
    private var sampleFontName: String?
    private var completionHandler: (_ rule: NumberingRule) -> Void
    
    @State private var rule: NumberingRule
    
    
    // MARK: View
    
    /// Creates a sheet for numbering the selected text.
    ///
    /// - Parameters:
    ///   - rule: The initial numbering rule.
    ///   - sampleLine: The first line to number, including its line ending, if any.
    ///   - sampleRange: The selection or insertion point within the sample line.
    ///   - sampleFontName: The editor font name for the sample line.
    ///   - completionHandler: The action to perform when the command is accepted.
    init(rule: NumberingRule, sampleLine: String, sampleRange: NSRange, sampleFontName: String? = nil, completionHandler: @escaping (_ rule: NumberingRule) -> Void) {
        
        self.rule = rule
        self.sampleLine = sampleLine
        self.sampleRange = sampleRange
        self.sampleFontName = sampleFontName
        self.completionHandler = completionHandler
    }
    
    
    var body: some View {
        
        VStack(alignment: .leading) {
            Section(.init("Sample:", table: "LineNumbering")) {
                let (line, highlightRange) = self.numberedSample
                
                SampleLineView(line: line, highlightRange: highlightRange)
                    .font(.custom(self.sampleFontName ?? "", size: 0))
                    .padding(.bottom)
            }
            
            Form {
                LabeledContent(.init("Insert at:", table: "LineNumbering")) {
                    VStack(alignment: .leading) {
                        Picker(.init("Insert at:", table: "LineNumbering"), selection: $rule.location) {
                            ForEach(NumberingRule.Location.allCases, id: \.self) {
                                Text($0.label)
                            }
                        }
                        .labelsHidden()
                        Toggle(.init("Skip empty lines", table: "LineNumbering"), isOn: $rule.skipsEmptyLines)
                    }
                    .accessibilityElement(children: .contain)
                }
                
                LabeledContent(.init("Start numbers at:", table: "LineNumbering")) {
                    StepperNumberField(value: $rule.start, in: 0...(.max))
                }
                .padding(.bottom)
                
                LabeledContent(.init("Padding:", table: "LineNumbering")) {
                    VStack(alignment: .leading) {
                        Picker(.init("Padding:", table: "LineNumbering"), selection: $rule.padding) {
                            ForEach(NumberingRule.Padding.allCases, id: \.self) {
                                Text($0.label)
                            }
                        }
                        .labelsHidden()
                        
                        HStack(alignment: .firstTextBaseline) {
                            Text("Digits:", tableName: "LineNumbering")
                                .accessibilityLabeledPair(role: .label, id: "digits", in: self.accessibility)
                                .foregroundStyle(self.rule.padding == .none ? .tertiary : .primary)
                            
                            StepperNumberField(value: self.minimumDigits, emptyValue: 0, in: 0...100,
                                               prompt: String(localized: "Auto", table: "LineNumbering", comment: "placeholder; for the digits field"))
                            .accessibilityLabeledPair(role: .content, id: "digits", in: self.accessibility)
                        }
                        .disabled(self.rule.padding == .none)
                    }
                    .accessibilityElement(children: .contain)
                }
                
                TextField(.init("Prefix:", table: "LineNumbering"), text: $rule.prefix,
                          prompt: Text("None", tableName: "LineNumbering"))
                TextField(.init("Suffix:", table: "LineNumbering"), text: $rule.suffix,
                          prompt: Text("None", tableName: "LineNumbering"))
            }
            
            SubmitButtonGroup(action: self.submit)
                .padding(.top)
        }
        .frame(maxWidth: 300)
    }
    
    
    // MARK: Private Methods
    
    /// The numbered sample line and the range of the inserted number.
    private var numberedSample: (line: String, highlightRange: Range<String.Index>?) {
        
        var line = self.sampleLine
        var highlightRange: NSRange?
        
        if let context = self.rule.number(line, in: [self.sampleRange]),
           let range = context.ranges.first,
           let number = context.strings.first
        {
            line = (line as NSString).replacingCharacters(in: range, with: number)
            highlightRange = NSRange(location: range.location, length: number.length)
        }
        
        if line.last?.isNewline == true {
            line.removeLast()
        }
        
        return (line, highlightRange.flatMap { Range($0, in: line) })
    }
    
    
    /// The minimum digit count, with zero representing automatic sizing.
    private var minimumDigits: Binding<Int> {
        
        Binding(get: { self.rule.minimumDigits ?? 0 },
                set: { self.rule.minimumDigits = ($0 == 0) ? nil : $0 })
    }
    
    
    /// Submits the current input.
    private func submit() {
        
        self.completionHandler(self.rule)
        self.dismiss()
    }
}


private extension NumberingRule.Location {
    
    /// The localized insertion location label.
    var label: LocalizedStringResource {
        
        switch self {
            case .lineStart:
                .init("NumberingRule.Location.lineStart.label",
                      defaultValue: "Line Start", table: "LineNumbering")
            case .afterIndent:
                .init("NumberingRule.Location.afterIndent.label",
                      defaultValue: "After Indent", table: "LineNumbering")
            case .lineEnd:
                .init("NumberingRule.Location.lineEnd.label",
                      defaultValue: "Line End", table: "LineNumbering")
            case .insertionPoints:
                .init("NumberingRule.Location.insertionPoints.label",
                      defaultValue: "Insertion Points", table: "LineNumbering")
        }
    }
}


private extension NumberingRule.Padding {
    
    /// The localized padding label.
    var label: LocalizedStringResource {
        
        switch self {
            case .none:
                .init("NumberingRule.Padding.none.label",
                      defaultValue: "None", table: "LineNumbering")
            case .leadingSpaces:
                .init("NumberingRule.Padding.leadingSpaces.label",
                      defaultValue: "Leading Spaces", table: "LineNumbering")
            case .leadingZeros:
                .init("NumberingRule.Padding.leadingZeros.label",
                      defaultValue: "Leading Zeros", table: "LineNumbering")
        }
    }
}


// MARK: - Preview

#Preview {
    LineNumberingView(rule: .init(), sampleLine: "  Dog 🐕", sampleRange: NSRange(2..<2), sampleFontName: "Menlo") { _ in }
        .scenePadding()
}
