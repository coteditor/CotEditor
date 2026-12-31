//
//  LayoutManager.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by nakamuxu on 2005-01-10.
//
//  ---------------------------------------------------------------------------
//
//  © 2004-2007 nakamuxu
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

import AppKit
import Invisible
import LineEnding
import StringUtils

class LayoutManager: NSLayoutManager, InvisibleDrawing, ValidationIgnorable {
    
    // MARK: Protocol Properties
    
    // InvisibleDrawing
    var showsControls = false
    var shownInvisibles: Set<Invisible> = []  { didSet { self.invalidateInvisibleDisplay() } }
    
    // ValidationIgnorable
    var ignoresDisplayValidation = false
    
    
    // MARK: Public Properties
    
    let lineEndingScanner: LineEndingScanner
    
    var usesAntialias = true
    
    var textFont: NSFont = .systemFont(ofSize: 0) {
        
        // store text font to avoid the issue where the line height can be inconsistent by using a fallback font
        // -> DO NOT use `self.firstTextView?.font`, because when the specified font doesn't support
        //    the first character of the text view content, it returns a fallback font for the first one.
        didSet {
            // cache metric values
            self.defaultLineHeight = self.defaultLineHeight(for: textFont)
            self.defaultBaselineOffset = self.defaultBaselineOffset(for: textFont)
            self.boundingBoxForControlGlyph = self.boundingBoxForControlGlyph(for: textFont)
        }
    }
    
    var showsInvisibles = false {
        
        didSet {
            guard showsInvisibles != oldValue else { return }
            
            self.invalidateInvisibleDisplay()
        }
    }
    
    var invisiblesColor: NSColor = .disabledControlTextColor
    var unemphasizedSelectedContentBackgroundColor: NSColor?
    
    var showsIndentGuides = false  { didSet { self.invalidateDisplay(forCharacterRange: self.attributedString().range) } }
    var tabWidth = 0
    var lineHeightMultiple: CGFloat = 1.0
    
    
    // MARK: Private Properties
    
    private var defaultLineHeight: CGFloat = 1.0
    private var defaultBaselineOffset: CGFloat = 0
    private var boundingBoxForControlGlyph: NSRect = .zero
    
    
    // MARK: Lifecycle
    
    init(lineEndingScanner: LineEndingScanner) {
        
        self.lineEndingScanner = lineEndingScanner
        
        super.init()
        
        self.delegate = self
        self.allowsNonContiguousLayout = true
    }
    
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        
        fatalError("init(coder:) has not been implemented")
    }
    
    
    // MARK: Layout Manager Methods
    
    override var textStorage: NSTextStorage? {
        
        willSet {
            NotificationCenter.default.removeObserver(self, name: NSTextStorage.willProcessEditingNotification, object: self.textStorage)
        }
        
        didSet {
            guard let textStorage else { return }
            
            NotificationCenter.default.addObserver(self, selector: #selector(resetLastResortFonts),
                                                   name: NSTextStorage.willProcessEditingNotification,
                                                   object: textStorage)
        }
    }
    
    
    /// Adjusts rect of last empty line.
    override func setExtraLineFragmentRect(_ fragmentRect: NSRect, usedRect: NSRect, textContainer container: NSTextContainer) {
        
        // -> The height of the extra line fragment should be the same as other normal fragments that are likewise customized in the delegate.
        var fragmentRect = fragmentRect
        fragmentRect.size.height = self.lineHeight
        var usedRect = usedRect
        usedRect.size.height = self.lineHeight
        
        super.setExtraLineFragmentRect(fragmentRect, usedRect: usedRect, textContainer: container)
    }
    
    
    /// Draws glyphs.
    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        
        NSGraphicsContext.saveGraphicsState()
        
        if NSGraphicsContext.currentContextDrawingToScreen() {
            NSGraphicsContext.current?.shouldAntialias = self.usesAntialias
        }
        
        if self.showsIndentGuides {
            self.drawIndentGuides(forGlyphRange: glyphsToShow, at: origin, color: self.invisiblesColor, tabWidth: self.tabWidth)
        }
        
        if self.showsInvisibles {
            self.drawInvisibles(forGlyphRange: glyphsToShow, at: origin, baselineOffset: self.baselineOffset(for: .horizontal))
        }
        
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        
        NSGraphicsContext.restoreGraphicsState()
    }
    
    
    /// Draws underline.
    override func drawUnderline(forGlyphRange glyphRange: NSRange, underlineType underlineVal: NSUnderlineStyle, baselineOffset: CGFloat, lineFragmentRect lineRect: NSRect, lineFragmentGlyphRange lineGlyphRange: NSRange, containerOrigin: NSPoint) {
        
        // move single underline position on the vertical orientation to the left side.
        if underlineVal == .single,
           let container = self.textContainer(forGlyphAt: glyphRange.location, effectiveRange: nil),
           container.layoutOrientation == .vertical
        {
            let rect = self.boundingRect(forGlyphRange: glyphRange, in: container).offset(by: containerOrigin)
            let underlineRect = NSRect(x: rect.minX, y: rect.midY + self.defaultLineHeight / 2 - 1, width: rect.width, height: 1)
            
            return underlineRect.fill()
        }
        
        super.drawUnderline(forGlyphRange: glyphRange, underlineType: underlineVal, baselineOffset: baselineOffset, lineFragmentRect: lineRect, lineFragmentGlyphRange: lineGlyphRange, containerOrigin: containerOrigin)
    }
    
    
    /// Fills background rectangles with a color.
    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int, forCharacterRange charRange: NSRange, color: NSColor) {
        
        // modify selected highlight color when the window is inactive
        // -> Otherwise, `.unemphasizedSelectedContentBackgroundColor` will be used forcibly and text becomes unreadable
        //    when the window appearance and theme are inconsistent.
        if color == .unemphasizedSelectedContentBackgroundColor,  // check if inactive
           let newColor = self.unemphasizedSelectedContentBackgroundColor,
           newColor != color
        {
            newColor.setFill()
        }
        
        super.fillBackgroundRectArray(rectArray, count: rectCount, forCharacterRange: charRange, color: color)
    }
    
    
    /// Invalidates display for the given character range.
    override func invalidateDisplay(forCharacterRange charRange: NSRange) {
        
        // ignore display validation during applying temporary attributes continuously
        // -> See `NSLayoutManager.groupTemporaryAttributesUpdate(in:work:)` for the usage of this option.
        if self.ignoresDisplayValidation { return }
        
        super.invalidateDisplay(forCharacterRange: charRange)
    }
    
    
    override func setGlyphs(_ glyphs: UnsafePointer<CGGlyph>, properties props: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes charIndexes: UnsafePointer<Int>, font aFont: NSFont, forGlyphRange glyphRange: NSRange) {
        
        guard self.textFont.isFixedPitch else {
            return super.setGlyphs(glyphs, properties: props, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
        }
        
        // fix the width of whitespace when the base font is fixed pitch.
        let newProps = UnsafeBufferPointer(start: props, count: glyphRange.length)
            .map { $0.subtracting(.elastic) }
        
        super.setGlyphs(glyphs, properties: newProps, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
    }
    
    
    // MARK: Invisible Drawing Methods
    
    func isInvalidInvisible(_ invisible: Invisible, at characterIndex: Int) -> Bool {
        
        switch invisible {
            case .newLine:
                self.lineEndingScanner.isInvalidLineEnding(at: characterIndex)
            default:
                false
        }
    }
    
    
    // MARK: Public Methods
    
    /// Fixed line height to avoid having different line height by composite font.
    var lineHeight: CGFloat {
        
        self.lineHeightMultiple * self.defaultLineHeight
    }
    
    
    /// Returns adjusted baseline offset to place glyphs vertically in the middle of a line.
    ///
    /// - Parameter layoutOrientation: The text layout orientation.
    /// - Returns: The baseline offset.
    func baselineOffset(for layoutOrientation: TextLayoutOrientation) -> CGFloat {
        
        switch layoutOrientation {
            case .vertical:
                return self.lineHeight / 2
            case .horizontal:
                // remove the space above to make glyphs visually center
                // -> Some fonts, such as Raanana in the system, can return a negative value for `.capHeight` (2026-11, macOS 27).
                let capHeight = (self.textFont.capHeight > 0) ? self.textFont.capHeight : self.textFont.ascender
                let diff = self.textFont.ascender - capHeight
                return (self.lineHeight + self.defaultBaselineOffset - diff) / 2
            @unknown default: fatalError()
        }
    }
}


extension LayoutManager: NSLayoutManagerDelegate {
    
    /// Adjusts line height to be all the same.
    func layoutManager(_ layoutManager: NSLayoutManager, shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>, lineFragmentUsedRect: UnsafeMutablePointer<NSRect>, baselineOffset: UnsafeMutablePointer<CGFloat>, in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        
        // avoid inconsistent line height by a composite font
        // -> The line height by normal input keeps consistent when overriding the related methods in NSLayoutManager.
        //    but then, the drawing won't be update properly when the font or line height is changed.
        // -> NSParagraphStyle's `.lineHeightMultiple` can also control the line height,
        //    but it causes an issue when the first character of the string uses a fallback font.
        lineFragmentRect.pointee.size.height = self.lineHeight
        lineFragmentUsedRect.pointee.size.height = self.lineHeight
        
        // vertically center the glyphs in the line fragment
        baselineOffset.pointee = self.baselineOffset(for: textContainer.layoutOrientation)
        
        return true
    }
    
    
    /// Treats control characters as whitespace to draw replacement glyphs.
    func layoutManager(_ layoutManager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction, forControlCharacterAt charIndex: Int) -> NSLayoutManager.ControlCharacterAction {
        
        // -> Then, the glyph width can be modified in `layoutManager(_:boundingBoxForControlGlyphAt:...)`.
        self.showsControlCharacter(at: charIndex, proposedAction: action) ? .whitespace : action
    }
    
    
    /// Makes a blank space to draw the replacement glyph in `drawGlyphs(forGlyphRange:at:)` later.
    func layoutManager(_ layoutManager: NSLayoutManager, boundingBoxForControlGlyphAt glyphIndex: Int, for textContainer: NSTextContainer, proposedLineFragment proposedRect: NSRect, glyphPosition: NSPoint, characterIndex charIndex: Int) -> NSRect {
        
        self.boundingBoxForControlGlyph
    }
    
    
    /// Avoids soft wrapping just after indent.
    func layoutManager(_ layoutManager: NSLayoutManager, shouldBreakLineByWordBeforeCharacterAt charIndex: Int) -> Bool {
        
        // check if the character is the first non-whitespace character after indent
        let string = self.attributedString().string as NSString
        
        for index in stride(from: charIndex - 1, through: 0, by: -1) {
            switch string.character(at: index) {
                case 0x9, 0x20:  // tab, space
                    continue
                case 0xA, 0xD, 0x85, 0x2028, 0x2029:  // newlines
                    return index == charIndex - 1
                default:
                    return true
            }
        }
        
        return charIndex == 0
    }
    
    
    /// Applies syntax highlighting on printing also.
    func layoutManager(_ layoutManager: NSLayoutManager, shouldUseTemporaryAttributes attrs: [NSAttributedString.Key: Any] = [:], forDrawingToScreen toScreen: Bool, atCharacterIndex charIndex: Int, effectiveRange effectiveCharRange: NSRangePointer?) -> [NSAttributedString.Key: Any]? {
        
        attrs
    }
}


// MARK: Private Extension

private extension LayoutManager {
    
    static let emojiTagCharacters = CharacterSet(charactersIn: "\u{E0020}"..."\u{E007F}")
    
    
    /// Sets the text font back to the emoji tag characters in the Last Resort font in the edited range before the text storage fixes the fonts.
    @objc func resetLastResortFonts(_ notification: Notification) {
        
        // workaround for a TextKit 1 issue where fixing the font of emoji tag characters that are already in the Last Resort font
        // spreads the Last Resort font over the characters that follow (2026-12, macOS 27).
        guard
            let textStorage = notification.object as? NSTextStorage,
            textStorage.layoutManagers.first === self
        else { return }
        
        let string = textStorage.string as NSString
        var searchRange = textStorage.editedRange
        while searchRange.length > 0 {
            let range = string.rangeOfCharacter(from: Self.emojiTagCharacters, options: .literal, range: searchRange)
            guard !range.isNotFound else { break }
            
            if (textStorage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont)?.fontName == "LastResort" {
                textStorage.addAttribute(.font, value: self.textFont, range: range)
            }
            searchRange = NSRange(range.upperBound..<searchRange.upperBound)
        }
    }
    
    
    /// Draw indent guides at every given indent width.
    ///
    /// - Parameters:
    ///   - glyphsToShow: The range of glyphs that are drawn.
    ///   - origin: The position of the text container in the coordinate system of the currently focused view.
    ///   - color: The color of guides.
    ///   - tabWidth: The number of spaces for an indent.
    func drawIndentGuides(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint, color: NSColor, tabWidth: Int) {
        
        guard tabWidth > 0 else { return assertionFailure() }
        
        let string = self.attributedString().string as NSString
        let charactersToShow = self.characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        
        // find indent indexes line by line
        var indentIndexes: [(lineRange: NSRange, indexes: [Int])] = []
        var lineStartIndex = self.lineEndingScanner.lineStartIndex(at: charactersToShow.location)
        while lineStartIndex < charactersToShow.upperBound {
            let lineContentsEndIndex = self.lineEndingScanner.lineContentsRange(for: NSRange(location: lineStartIndex, length: 0)).upperBound
            let range = NSRange(lineStartIndex..<min(lineContentsEndIndex, charactersToShow.upperBound))
            lineStartIndex = self.lineEndingScanner.lineRange(at: lineStartIndex).upperBound
            
            var indexes: [Int] = []
            var spaceCount = 0
            loop: for characterIndex in range.lowerBound..<range.upperBound {
                let isIndentLevel = spaceCount.isMultiple(of: tabWidth) && spaceCount > 0
                
                switch string.character(at: characterIndex) {
                    case 0x20:  // space
                        spaceCount += 1
                    case 0x9:  // tab
                        spaceCount += tabWidth - (spaceCount % tabWidth)
                    default:
                        break loop
                }
                
                if isIndentLevel {
                    indexes.append(characterIndex)
                }
            }
            
            guard !indexes.isEmpty else { continue }
            
            indentIndexes.append((range, indexes))
        }
        
        guard
            !indentIndexes.isEmpty,
            let context = NSGraphicsContext.current?.cgContext
        else { return }
        
        NSGraphicsContext.saveGraphicsState()
        
        color.set()
        let lineWidth: CGFloat = 0.5
        
        // draw guides logical line by logical line
        for (lineRange, indexes) in indentIndexes {
            // calculate vertical area to draw lines
            let glyphIndex = self.glyphIndexForCharacter(at: lineRange.location)
            var effectiveRange: NSRange = .notFound
            let lineFragment = self.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: &effectiveRange)
            let guideLength: CGFloat = {
                guard !effectiveRange.contains(lineRange.upperBound - 1) else { return lineFragment.height }
                
                let lastGlyphIndex = self.glyphIndexForCharacter(at: lineRange.upperBound - 1)
                let lastLineFragment = self.lineFragmentRect(forGlyphAt: lastGlyphIndex, effectiveRange: nil)
                
                // check whether hanging indent is enabled
                guard lastLineFragment.minX != lineFragment.minX else { return lineFragment.height }
                
                return lastLineFragment.maxY - lineFragment.minY
            }()
            let guideSize = NSSize(width: lineWidth, height: guideLength)
            
            // draw lines
            for index in indexes {
                let glyphIndex = self.glyphIndexForCharacter(at: index)
                let glyphLocation = self.location(forGlyphAt: glyphIndex)
                let guideOrigin = lineFragment.origin
                    .offset(by: origin)
                    .offsetBy(dx: glyphLocation.x)
                    .aligned(in: context)
                let guideRect = NSRect(origin: guideOrigin, size: guideSize)
                
                guideRect.fill()
            }
        }
        
        NSGraphicsContext.restoreGraphicsState()
    }
}


private extension CGPoint {
    
    /// Make the point pixel-perfect in the device space of the given context.
    ///
    /// - Parameter context: The graphics context in which the receiver is drawn.
    /// - Returns: An adjusted point.
    func aligned(in context: CGContext) -> Self {
        
        let point = context.convertToDeviceSpace(self)
        let rounded = Self(x: point.x.rounded(), y: point.y.rounded())
        
        return context.convertToUserSpace(rounded)
    }
}
