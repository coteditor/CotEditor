//
//  UnicodeInputView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2014-05-06.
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
import CharacterInfo
import Defaults

struct UnicodeInputView: View {
    
    @State var codePoint: String = ""
    var completionHandler: (_ character: Character) -> Void = { _ in }
    
    
    // MARK: View
    
    var body: some View {
        
        VStack(alignment: .leading) {
            HStack(alignment: .center) {
                Text(self.pictureString ?? "⬚")
                    .font(.system(size: 26))
                    .accessibilityHidden(self.character == nil)
                    .frame(minWidth: 30, minHeight: 30)
                
                Text(self.characterInformation ?? String(localized: "Invalid code", table: "UnicodeInput", comment: "noun; message"))
                    .help(self.characterInformation ?? "")
                    .controlSize(.small)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(self.character != nil ? .primary : .secondary)
            
            InsetTextField(text: $codePoint, prompt: "U+1F600")
                .onSubmit(self.submit)
                .inset(.leading, 18)
                .monospacedDigit()
                .accessibilityLabel(.init("Unicode code point", table: "UnicodeInput", comment: "noun; accessibility label"))
                .overlay(alignment: .leadingFirstTextBaseline) {
                    Menu {
                        let scalars = UserDefaults.standard[.unicodeHistory]
                            .compactMap(UTF32.CodeUnit.init(codePoint:))
                            .compactMap(UnicodeScalar.init)
                        
                        Section(.init("Recents", table: "UnicodeInput", comment: "menu item header")) {
                            ForEach(scalars, id: \.self) { scalar in
                                Button {
                                    self.codePoint = scalar.codePoint
                                } label: {
                                    Text(AttributedString(scalar.codePoint.padding(toLength: 9, withPad: " ", startingAt: 0), attributes: .init()
                                        .font(Font(NSFont.alternativeMonospacedSystemFont())
                                             )) +
                                         AttributedString(scalar.name ?? "–", attributes: .init()
                                            .foregroundColor(.secondary)
                                            .font(.footnote)
                                         ))
                                }
                            }
                        }
                        
                        if !scalars.isEmpty {
                            Button(.init("Clear Recents", table: "UnicodeInput", comment: "verb; menu item"),
                                   role: .destructive, action: self.clearRecents)
                        }
                    } label: {
                        EmptyView()
                    }
                    .accessibilityLabel(.init("Recents", table: "UnicodeInput"))
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .frame(width: 16)
                    .padding(.leading, 4)
                }
        }
        .frame(width: 160)
    }
    
    
    // MARK: Private Methods
    
    /// The input Unicode character.
    private var character: Character? {
        
        UTF32.CodeUnit(codePoint: self.codePoint)
            .flatMap(Unicode.Scalar.init)
            .map(Character.init)
    }
    
    
    /// The string to preview the input character.
    private var pictureString: String? {
        
        (self.character?.isNewline == true) ? " " : self.character.map(String.init)
    }
    
    
    /// The information of the character to display.
    private var characterInformation: String? {
        
        guard let scalar = self.character?.unicodeScalars.first else { return nil }
        
        return scalar.name ?? scalar.codePoint
    }
    
    
    /// Inputs Unicode character to the parent text view.
    private func submit() {
        
        guard let character = self.character else { return NSSound.beep() }
        
        self.completionHandler(character)
        self.codePoint = ""
        
        if let codePoint = character.unicodeScalars.first?.codePoint {
            UserDefaults.standard[.unicodeHistory].appendUnique(codePoint, maximum: 10)
        }
    }
    
    
    /// Clears the recent history.
    private func clearRecents() {
        
        UserDefaults.standard[.unicodeHistory].removeAll()
    }
}


// MARK: Private Extensions

private extension UTF32.CodeUnit {
    
    /// Initializes from a possible Unicode code point representation, such as `U+1F600`, `1f600`, and `0x1F600`.
    ///
    /// - Parameter codePoint: The code point representation.
    init?(codePoint: String) {
        
        guard let hexString = codePoint.wholeMatch(of: /(U\+|0x|\\u)?(?<number>[0-9a-f]{1,6})/.ignoresCase())?.number else { return nil }
        
        self.init(hexString, radix: 16)
    }
}


// MARK: - Preview

#Preview("Empty") {
    UnicodeInputView(codePoint: "")
        .scenePadding()
}

#Preview("𓆏") {
    UnicodeInputView(codePoint: "U+1318F")
        .scenePadding()
}
