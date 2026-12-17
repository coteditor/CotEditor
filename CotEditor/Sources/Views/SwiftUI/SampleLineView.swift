//
//  SampleLineView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-12-17.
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

import CoreText
import SwiftUI

struct SampleLineView: View {
    
    var line: String
    var highlightRange: Range<String.Index>?
    
    private static let borderWidth: CGFloat = 1
    private static let canvasOutset: CGFloat = 6
    
    @Environment(\.font) private var font
    @Environment(\.fontResolutionContext) private var fontResolutionContext
    
    
    var body: some View {
        
        GroupBox {
            self.sample
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .offset(y: self.verticalOffset)
                .padding(4)
        }
    }
    
    
    /// The sample line with the highlighted text kept visible.
    @ViewBuilder private var sample: some View {
        
        if let range = self.highlightRange, !range.isEmpty {
            Text(self.line)
                .hidden()  // use the native text size
                .overlay {
                    Canvas { context, size in
                        let inset = Self.canvasOutset
                        let textSize = CGSize(width: size.width - 2 * inset, height: size.height - 2 * inset)
                        
                        context.translateBy(x: inset, y: inset)
                        self.drawSample(in: &context, size: textSize, highlighting: range)
                    }
                    .padding(-Self.canvasOutset)  // room for the highlight box
                }
                .accessibilityRepresentation {
                    let isEntireLine = (range == self.line.startIndex..<self.line.endIndex)
                    
                    Text(self.line)
                        .accessibilityCustomContent(.init(.init("Highlighted text", comment: "accessibility label; refer to Apple’s translation in BlissReader.framework")),
                                                    isEntireLine ? nil : Text(self.line[range]), importance: .high)
                }
        } else {
            Text(self.line)
        }
    }
    
    
    /// The environment font resolved for Core Text.
    private var ctFont: CTFont {
        
        (self.font ?? .body).resolve(in: self.fontResolutionContext).ctFont
    }
    
    
    /// The vertical offset to center the capital letters, rather than the text frame, in the box.
    private var verticalOffset: CGFloat {
        
        let font = self.ctFont
        let offset = (CTFontGetDescent(font) - CTFontGetAscent(font) + CTFontGetCapHeight(font)) / 2
        
        // -> The highlight box is also limited for fonts with extreme metrics.
        return offset.rounded().clamped(to: -2...2)
    }
    
    
    /// Draws the entire line with a common origin for all tab stops.
    ///
    /// - Parameters:
    ///   - context: The graphics context to draw into.
    ///   - size: The available size.
    ///   - range: The range to highlight.
    private func drawSample(in context: inout GraphicsContext, size: CGSize, highlighting range: Range<String.Index>) {
        
        let environment = context.environment
        let font = self.ctFont
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.defaultTabInterval = paragraphStyle.tabStops.first?.location ?? 0  // repeat the system tab stops
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .paragraphStyle: paragraphStyle,
            .foregroundColor: Color.primary.resolve(in: environment).cgColor,
        ]
        let text = NSMutableAttributedString(string: self.line, attributes: attributes)
        text.addAttribute(.sampleHighlight, value: true, range: NSRange(range, in: self.line))
        
        var line = CTLineCreateWithAttributedString(text)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        var bounds = line.highlightBounds
        
        // truncate both ends to keep the highlighted text in view
        if width > size.width, !bounds.isNull {
            let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
            let tokenWidth = CTLineGetTypographicBounds(ellipsis, nil, nil, nil)
            let offset = max(0, min(bounds.midX - size.width / 2, bounds.minX - tokenWidth, width - size.width))
            let tail = CTLineCreateTruncatedLine(line, offset + size.width, .end, ellipsis) ?? line
            let truncated = CTLineCreateTruncatedLine(tail, size.width, .start, ellipsis) ?? tail
            let highlight = truncated.highlightBounds
            
            if !highlight.isNull, highlight.maxX <= size.width,
               highlight.width >= bounds.width || bounds.width > size.width - 2 * tokenWidth
            {
                line = truncated
                bounds = highlight
            } else {
                // -> truncation can discard highlighted whitespace or text in a bidirectional line
                context.clip(to: Path(CGRect(origin: .zero, size: size).insetBy(dx: -Self.borderWidth, dy: -Self.canvasOutset)))
                context.translateBy(x: -offset, y: 0)
            }
        }
        
        let scale = environment.displayScale
        let baseline = ((size.height + CTFontGetAscent(font) - CTFontGetDescent(font)) / 2 * scale).rounded() / scale
        
        if !bounds.isNull {
            // center the box on the capital letters, as the text frame can be uneven depending on the font
            let capHeight = (CTFontGetCapHeight(font) * scale).rounded() / scale
            let margin = ((CTFontGetDescent(font) + 1) * scale).rounded() / scale
            let minX = (bounds.minX * scale).rounded() / scale
            let maxX = (bounds.maxX * scale).rounded() / scale
            let minY = max(baseline - capHeight - margin, Self.borderWidth - Self.canvasOutset)  // keep the box in the canvas
            let rect = CGRect(x: minX, y: minY, width: maxX - minX, height: baseline + margin - minY)
                .insetBy(dx: -Self.borderWidth / 2, dy: -Self.borderWidth / 2)
            let path = Path(roundedRect: rect, cornerRadius: rect.height / 4)
            context.fill(path, with: .style(.tint.opacity(0.18)))
            context.stroke(path, with: .style(.tint), lineWidth: Self.borderWidth)
        }
        
        context.withCGContext { cgContext in
            cgContext.translateBy(x: 0, y: baseline)
            cgContext.scaleBy(x: 1, y: -1)
            CTLineDraw(line, cgContext)
        }
    }
}


private extension NSAttributedString.Key {
    
    static let sampleHighlight = NSAttributedString.Key("sampleHighlight")
}


private extension CTLine {
    
    /// The horizontal bounds of the highlighted runs in the line.
    var highlightBounds: CGRect {
        
        (CTLineGetGlyphRuns(self) as! [CTRun])
            .filter { CTRunGetGlyphCount($0) > 0 }
            .filter { (CTRunGetAttributes($0) as NSDictionary)[NSAttributedString.Key.sampleHighlight] != nil }
            .reduce(into: .null) { bounds, run in
                var position = CGPoint.zero
                unsafe CTRunGetPositions(run, CFRange(location: 0, length: 1), &position)
                let width = CTRunGetTypographicBounds(run, CFRange(), nil, nil, nil)
                bounds = bounds.union(CGRect(origin: position, size: CGSize(width: width, height: 0)))
            }
    }
}


// MARK: - Preview

#Preview {
    let line = "Dog, 🐕 ポチ, 1"
    
    SampleLineView(line: line, highlightRange: line.range(of: "🐕 ポチ"))
        .scenePadding()
}
