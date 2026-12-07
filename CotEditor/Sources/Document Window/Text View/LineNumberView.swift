//
//  LineNumberView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by nakamuxu on 2005-03-30.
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
import Combine
import CoreText.CTFont
import ControlUI
import GitClient
import LineDiff
import LineEnding
import StringUtils

final class LineNumberView: NSRulerView {
    
    private struct DrawingInfo: Equatable {
        
        var fontSize: CGFloat
        var charWidth: CGFloat
        var digitGlyphs: [CGGlyph]
        var tickLength: CGFloat
        var changeMarkThickness: CGFloat
        var changeMarkInset: CGFloat  // from the edge of the view
        var changeMarkSpace: CGFloat  // the thickness of the view to add for the marks
        
        
        init(font: CGFont, fontSize: CGFloat, scale: CGFloat) {
            
            self.fontSize = scale * fontSize
            
            let ctFont = CTFontCreateWithGraphicsFont(font, self.fontSize, nil, nil)
            self.digitGlyphs = (0...9).map { ctFont.glyph(for: Character(String($0))) }
            self.charWidth = ctFont.advance(for: self.digitGlyphs[8]).width  // use '8' to get width
            
            self.tickLength = self.fontSize / 3
            self.changeMarkThickness = max((self.fontSize * 0.4).rounded(), 3)
            let margin = (self.fontSize * 0.2).rounded()
            self.changeMarkInset = (self.charWidth / 2).rounded(.down) + margin
            self.changeMarkSpace = self.changeMarkThickness + margin
        }
    }
    
    
    private enum ColorStrength: Double {
        
        case normal = 0.6
        case bold = 1.0
        case stroke = 0.4
        
        static let highContrastCoefficient = 0.4
    }
    
    
    private struct Line {
        
        var rect: NSRect
        var number: Int
        var isSelected: Bool
    }
    
    
    // MARK: Public Properties
    
    var lineChanges: GitLineChanges?  { didSet { self.needsDisplay = true } }
    
    
    // MARK: Private Properties
    
    private let lineNumberFont: CGFont = NSFont.lineNumberFont().cgFont
    private let boldLineNumberFont: CGFont = NSFont.lineNumberFont(weight: .medium).cgFont
    private lazy var highContrastBoldLineNumberFont: CGFont = NSFont.lineNumberFont(weight: .semibold).cgFont
    
    private let minimumNumberOfDigits = 3
    
    private var drawingInfo: DrawingInfo?
    private var needsUpdateDrawingInfo = false
    @Invalidating(.display) private var textColor: NSColor = .textColor
    
    private var textViewObservers: Set<AnyCancellable> = []
    
    private var draggingInfo: DraggingInfo?
    
    
    // MARK: Lifecycle
    
    init(textView: NSTextView, scrollView: NSScrollView, orientation: NSRulerView.Orientation) {
        
        super.init(scrollView: scrollView, orientation: orientation)
        
        self.reservedThicknessForMarkers = 0
        
        self.clientView = textView
        self.updateDrawingInfo()
        self.observeTextView(textView)
    }
    
    
    @available(*, unavailable)
    required init(coder: NSCoder) {
        
        fatalError("init(coder:) has not been implemented")
    }
    
    
    // MARK: View Methods
    
    override func accessibilityLabel() -> String? {
        
        String(localized: "Line Numbers", table: "Document", comment: "accessibility label")
    }
    
    
    override var isFlipped: Bool {
        
        false
    }
    
    
    override func viewWillDraw() {
        
        super.viewWillDraw()
        
        if self.needsUpdateDrawingInfo {
            self.updateDrawingInfo()
            self.needsUpdateDrawingInfo = false
        }
    }
    
    
    override func draw(_ dirtyRect: NSRect) {
        
        self.drawHashMarksAndLabels(in: dirtyRect)
    }
    
    
    override func drawHashMarksAndLabels(in rect: NSRect) {
        
        NSGraphicsContext.saveGraphicsState()
        
        // workaround opaque background (2026-08, macOS 27 SDK)
        if let textView, textView.isOpaque {
            textView.backgroundColor.setFill()
            rect.intersection(self.bounds).fill()
        }
        
        self.drawNumbers(in: rect)
        
        NSGraphicsContext.restoreGraphicsState()
    }
    
    
    // MARK: Private Methods
    
    /// The client text view.
    private var textView: NSTextView? {
        
        self.clientView as? NSTextView
    }
    
    
    /// The total number of lines in the text view.
    private var numberOfLines: Int {
        
        guard let textView else { return 0 }
        
        return textView.lineNumber(at: textView.string.length)
    }
    
    
    /// Returns line number font for selected lines by considering the current accessibility setting.
    private var effectiveBoldLineNumberFont: CGFont {
        
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            ? self.highContrastBoldLineNumberFont
            : self.boldLineNumberFont
    }
    
    
    /// Draws line numbers.
    ///
    /// - Parameter rect: The drawing rectangle.
    private func drawNumbers(in rect: NSRect) {
        
        guard
            let drawingInfo,
            let textView,
            let layoutManager = textView.layoutManager as? LayoutManager
        else { return }
        
        guard
            let range = textView.range(for: textView.visibleRect),
            let context = NSGraphicsContext.current?.cgContext
        else { return assertionFailure() }
        
        context.setFont(self.lineNumberFont)
        context.setFontSize(drawingInfo.fontSize)
        context.setFillColor(self.foregroundColor().cgColor)
        context.setStrokeColor(self.foregroundColor(.stroke).cgColor)
        
        let isVerticalText = textView.layoutOrientation == .vertical
        let numberOfLines = isVerticalText ? self.numberOfLines : nil
        let scale = textView.scale
        
        // -> The change marks are drawn along the edge opposite to the text view.
        let padding = (self.scrollView as? BidiScrollView)?.contentDirection == .rightToLeft
            ? drawingInfo.charWidth + drawingInfo.changeMarkSpace
            : drawingInfo.charWidth
        
        // adjust drawing coordinate
        let relativePoint = self.convert(NSPoint.zero, from: textView)
        let originOffset = scale * textView.textContainerOrigin.y
        let lineOffset = scale * layoutManager.baselineOffset(for: textView.layoutOrientation)
        switch textView.layoutOrientation {
            case .horizontal:
                context.translateBy(x: self.bounds.maxX, y: relativePoint.y - originOffset)
            case .vertical:
                context.translateBy(x: relativePoint.x - originOffset, y: 0)
            @unknown default: fatalError()
        }
        
        // enumerate lines once to share them between the change marks and the labels
        let options: NSTextView.LineEnumerationOptions = isVerticalText ? .onlySelectionBoundary : []
        var lines: [Line] = []
        textView.enumerateLineFragments(in: range, options: options) { lines.append(Line(rect: $0, number: $1, isSelected: $2)) }
        
        // draw change marks
        self.drawChangeMarks(for: lines, context: context)
        
        // draw labels
        var glyphs: [CGGlyph] = []
        var positions: [CGPoint] = []
        var boldGlyphs: [CGGlyph] = []
        var boldPositions: [CGPoint] = []
        for line in lines {
            let y = (scale * -line.rect.minY) - lineOffset
            
            // draw tick
            if isVerticalText {
                let rect = CGRect(x: y.rounded() + 0.5, y: 1, width: 0, height: drawingInfo.tickLength)
                context.stroke(rect, width: scale)
            }
            
            // skip intermediate lines by vertical orientation
            let drawsNumber = !isVerticalText || line.number.isMultiple(of: 5) || line.number == 1 || line.number == numberOfLines
            guard line.isSelected || drawsNumber else { continue }
            
            let digits = line.number.digits
            
            // calculate base position
            let basePosition = isVerticalText
                ? CGPoint(x: y + drawingInfo.charWidth * Double(digits.count) / 2, y: drawingInfo.fontSize)
                : CGPoint(x: -padding, y: y)
            
            // get glyphs and positions
            let linePositions: [CGPoint] = digits.indices
                .map { basePosition.offsetBy(dx: -Double($0 + 1) * drawingInfo.charWidth) }
            let lineGlyphs: [CGGlyph] = digits
                .map { drawingInfo.digitGlyphs[$0] }
            
            if line.isSelected {
                boldGlyphs += lineGlyphs
                boldPositions += linePositions
            } else {
                glyphs += lineGlyphs
                positions += linePositions
            }
        }
        
        context.showGlyphs(glyphs, at: positions)
        
        if !boldGlyphs.isEmpty {
            context.setFillColor(self.foregroundColor(.bold).cgColor)
            context.setFont(self.effectiveBoldLineNumberFont)
            context.showGlyphs(boldGlyphs, at: boldPositions)
        }
    }
    
    
    /// Draws the marks for the changes in the Git repository along the edge opposite to the text view.
    ///
    /// - Note: The origin of the context must be at the top of the text container.
    ///
    /// - Parameters:
    ///   - visibleLines: The lines to draw the marks for.
    ///   - context: The graphics context to draw in.
    private func drawChangeMarks(for visibleLines: [Line], context: CGContext) {
        
        guard
            let lineChanges,
            !lineChanges.isEmpty,
            let drawingInfo,
            let (firstIndex, positions) = self.lineEdges(of: visibleLines)
        else { return }
        
        let lines = firstIndex..<(firstIndex + positions.count - 1)
        let differences = [(lineChanges.staged, true), (lineChanges.unstaged, false)]
        let thickness = drawingInfo.changeMarkThickness
        
        context.saveGState()
        defer { context.restoreGState() }
        
        // draw bars beside the changed lines
        for (difference, isStaged) in differences {
            for lineRange in difference.changedLines.rangeView(of: lines) {
                var start = positions[lineRange.lowerBound - firstIndex]
                var end = positions[lineRange.upperBound - firstIndex]
                
                // -> The bar that continues outside the visible lines must not show its round end.
                if difference.changedLines.contains(lineRange.lowerBound - 1) {
                    start -= thickness
                }
                if difference.changedLines.contains(lineRange.upperBound) {
                    end += thickness
                }
                
                self.drawChangeMark(from: start, to: end, isStaged: isStaged, drawingInfo: drawingInfo, context: context)
            }
        }
        
        // draw dots where lines are removed
        let numberOfLines = self.numberOfLines
        for (difference, isStaged) in differences {
            for index in difference.removalBoundaries.rangeView(of: lines.lowerBound..<(lines.upperBound + 1)).joined() {
                // -> The dots at the top and the end of the document must not stick out of the lines.
                let position = switch index {
                    case 0: positions[0] + thickness / 2
                    case numberOfLines: positions[index - firstIndex] - thickness / 2
                    default: positions[index - firstIndex]
                }
                
                self.drawChangeMark(from: position - thickness / 2, to: position + thickness / 2, isStaged: isStaged, drawingInfo: drawingInfo, context: context)
            }
        }
    }
    
    
    /// Draws a mark with round ends, which is filled lightly and outlined unless the change is staged.
    ///
    /// - Parameters:
    ///   - start: The position along the line progression where the mark starts.
    ///   - end: The position along the line progression where the mark ends.
    ///   - isStaged: Whether the change is staged.
    ///   - drawingInfo: The metrics to draw with.
    ///   - context: The graphics context to draw in.
    private func drawChangeMark(from start: CGFloat, to end: CGFloat, isStaged: Bool, drawingInfo: DrawingInfo, context: CGContext) {
        
        let thickness = drawingInfo.changeMarkThickness
        let inset = drawingInfo.changeMarkInset
        let rect = switch self.orientation {
            case .verticalRuler where (self.scrollView as? BidiScrollView)?.contentDirection == .rightToLeft:
                CGRect(x: -inset - thickness, y: -end, width: thickness, height: end - start)
            case .verticalRuler:
                CGRect(x: inset - self.bounds.width, y: -end, width: thickness, height: end - start)
            case .horizontalRuler:
                CGRect(x: -end, y: self.bounds.height - inset - thickness, width: end - start, height: thickness)
            @unknown default:
                fatalError()
        }
        let radius = min(rect.width, rect.height) / 2
        let color = NSColor.controlAccentColor
        
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.setFillColor(color.withAlphaComponent(isStaged ? 1 : 0.35).cgColor)
        context.fillPath()
        
        guard !isStaged, radius > 0.5 else { return }
        
        context.addPath(CGPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: radius - 0.5, cornerHeight: radius - 0.5, transform: nil))
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(1)
        context.strokePath()
    }
    
    
    /// Finds the edges of the given lines along the line progression.
    ///
    /// - Parameters:
    ///   - lines: The consecutive lines.
    /// - Returns: The index of the first line and the positions of the tops of the lines from the top of the text container followed by the bottom of the last line, or `nil` if there are no lines.
    private func lineEdges(of lines: [Line]) -> (firstIndex: Int, positions: [CGFloat])? {
        
        guard
            let textView,
            let layoutManager = textView.layoutManager as? LayoutManager,
            let firstLine = lines.first,
            let lastLine = lines.last
        else { return nil }
        
        let scale = textView.scale
        
        // collect the positions of the tops of the lines
        var positions = lines.map { scale * $0.rect.minY }
        
        // add the bottom of the last line that can be wrapped
        // -> The rect is empty if the end of the line is far below the visible area and not laid out yet.
        let lineRange = layoutManager.lineEndingScanner.lineRange(for: lastLine.number) ?? NSRange()
        let bottomRect = lineRange.isEmpty
            ? lastLine.rect
            : layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: lineRange.upperBound - 1), effectiveRange: nil, withoutAdditionalLayout: true)
        positions.append(scale * (bottomRect.isEmpty ? textView.visibleRect.maxY - textView.textContainerOrigin.y : bottomRect.maxY))
        
        return (firstLine.number - 1, positions)
    }
    
    
    /// Returns foreground color by considering the current accessibility setting.
    ///
    /// - Parameter strength: The color strength.
    /// - Returns: The foreground color adjusted for the current accessibility setting.
    private func foregroundColor(_ strength: ColorStrength = .normal) -> NSColor {
        
        let fraction = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            ? strength.rawValue + ColorStrength.highContrastCoefficient
            : strength.rawValue
        
        return fraction < 1
            ? self.textColor.withAlphaComponent(1 - fraction)
            : self.textColor
    }
    
    
    /// Updates parameters related to drawing and layout based on textView's status.
    private func updateDrawingInfo() {
        
        guard
            let textView,
            let editorFont = textView.font
        else { return assertionFailure() }
        
        let drawingInfo = DrawingInfo(font: self.lineNumberFont, fontSize: editorFont.pointSize, scale: textView.scale)
        
        guard self.drawingInfo != drawingInfo else { return }
        
        self.drawingInfo = drawingInfo
        self.needsDisplay = true
        
        self.updateRuleThickness()
    }
    
    
    /// Updates receiver's rule thickness based on drawingInfo and textView's status.
    private func updateRuleThickness() {
        
        guard let drawingInfo else { return }
        
        var ruleThickness: CGFloat
        switch self.orientation {
            case .verticalRuler:
                let numberOfDigits = max(self.numberOfLines.digits.count, self.minimumNumberOfDigits)
                ruleThickness = max(CGFloat(numberOfDigits + 2) * drawingInfo.charWidth + drawingInfo.changeMarkSpace, 32)
            case .horizontalRuler:
                ruleThickness = max(2 * drawingInfo.fontSize + drawingInfo.tickLength + drawingInfo.changeMarkSpace, 20)
            @unknown default:
                fatalError()
        }
        
        ruleThickness.round(.up)
        
        guard ruleThickness != self.ruleThickness else { return }
        
        self.ruleThickness = ruleThickness
    }
    
    
    /// Observes textView's update to update line number drawing.
    ///
    /// - Parameter textView: The text view to observe.
    private func observeTextView(_ textView: NSTextView) {
        
        assert(textView.enclosingScrollView?.contentView != nil)
        
        self.textViewObservers = [
            NotificationCenter.default.publisher(for: NSTextStorage.didProcessEditingNotification, object: textView.textStorage)
                .map { $0.object as! NSTextStorage }
                .filter { $0.editedMask.contains(.editedCharacters) }
                .sink { [weak self] _ in
                    // -> The digit of the line numbers affect the rule thickness.
                    if self?.orientation == .verticalRuler {
                        DispatchQueue.main.async { [weak self] in
                            self?.updateRuleThickness()
                        }
                    }
                    self?.needsDisplay = true
                },
            
            NotificationCenter.default.publisher(for: EditorTextView.DidLiveChangeSelectionMessage.name, object: textView)
                .sink { [weak self] _ in self?.needsDisplay = true },
            
            NotificationCenter.default.publisher(for: NSView.frameDidChangeNotification, object: textView)
                .sink { [weak self] _ in self?.needsDisplay = true },
            
            NotificationCenter.default.publisher(for: NSView.boundsDidChangeNotification, object: textView.enclosingScrollView?.contentView)
                .sink { [weak self] _ in self?.needsDisplay = true },
            
            textView.publisher(for: \.defaultParagraphStyle?.lineHeightMultiple)
                .sink { [weak self] _ in self?.needsDisplay = true },
            
            textView.publisher(for: \.textColor, options: .initial)
                .compactMap(\.self)
                .sink { [weak self] in self?.textColor = $0 },
            
            textView.publisher(for: \.font)
                .sink { [weak self] _ in self?.needsUpdateDrawingInfo = true },
            
            textView.publisher(for: \.scale)
                .sink { [weak self] _ in self?.needsUpdateDrawingInfo = true },
        ]
    }
}


// MARK: - Controlling Text View

extension LineNumberView {
    
    private struct DraggingInfo {
        
        var index: Int
        var selectedRanges: [NSRange]
    }
    
    
    // MARK: View Methods
    
    /// Scrolls parent textView with scroll event.
    override func scrollWheel(with event: NSEvent) {
        
        self.textView?.scrollWheel(with: event)
    }
    
    
    /// Starts selecting correspondent lines in text view with a dragging / clicking event.
    override func mouseDown(with event: NSEvent) {
        
        guard
            let textView,
            let window
        else { return assertionFailure() }
        
        // get start point
        let point = window.convertPoint(toScreen: event.locationInWindow)
        let index = textView.characterIndex(for: point)
        
        let selectedRanges = textView.selectedRanges.map(\.rangeValue)
        
        self.draggingInfo = DraggingInfo(index: index, selectedRanges: selectedRanges)
        
        // for single click event
        self.selectLines(with: event)
    }
    
    
    /// Selects lines while dragging event.
    override func mouseDragged(with event: NSEvent) {
        
        self.selectLines(with: event)
    }
    
    
    /// Ends selecting correspondent lines in text view with drag event.
    override func mouseUp(with event: NSEvent) {
        
        self.draggingInfo = nil
    }
    
    
    // MARK: Private Methods
    
    /// Selects lines while dragging event.
    ///
    /// - Parameter event: The dragging event.
    private func selectLines(with event: NSEvent) {
        
        guard
            let textView,
            let window,
            let draggingInfo
        else { return assertionFailure() }
        
        // scroll text view if needed
        let point = textView.convert(event.locationInWindow, from: nil)  // textView-based
        textView.scrollToVisible(NSRect(origin: point, size: .zero))
        
        // move focus to textView
        window.makeFirstResponderDiscardingMarkedText(textView)
        
        // select lines
        let pointInScreen = window.convertPoint(toScreen: event.locationInWindow)
        let currentIndex = textView.characterIndex(for: pointInScreen)
        let clickedIndex = draggingInfo.index
        let string = textView.string as NSString
        let currentLineRange = string.lineRange(at: currentIndex)
        let clickedLineRange = string.lineRange(at: clickedIndex)
        var range = currentLineRange.union(clickedLineRange)
        
        let affinity: NSSelectionAffinity = (currentIndex < clickedIndex) ? .upstream : .downstream
        
        // with Command key (add selection)
        if event.modifierFlags.contains(.command) {
            var selectedRanges: [NSRange] = []
            var intersects = false
            
            for selectedRange in draggingInfo.selectedRanges {
                if selectedRange.lowerBound <= range.lowerBound, range.upperBound <= selectedRange.upperBound {  // exclude
                    let range1 = NSRange(selectedRange.lowerBound..<range.lowerBound)
                    let range2 = NSRange(range.upperBound..<selectedRange.upperBound)
                    
                    if !range1.isEmpty {
                        selectedRanges.append(range1)
                    }
                    if !range2.isEmpty {
                        selectedRanges.append(range2)
                    }
                    
                    intersects = true
                    continue
                }
                
                // add
                selectedRanges.append(selectedRange)
            }
            
            if !intersects {  // add current dragging selection
                selectedRanges.append(range)
            }
            
            textView.setSelectedRanges(selectedRanges as [NSValue], affinity: affinity, stillSelecting: false)
            
            return
        }
        
        // with Shift key (expand selection)
        if event.modifierFlags.contains(.shift) {
            let selectedRange = textView.selectedRange
            
            if selectedRange.contains(currentIndex) {  // reduce
                let inUpperSelection = (currentIndex - selectedRange.lowerBound) < selectedRange.length / 2
                range = inUpperSelection  // clicked upper half section of selected range
                    ? NSRange(currentIndex..<selectedRange.upperBound)
                    : NSRange(selectedRange.lowerBound..<currentLineRange.upperBound)
                
            } else {  // expand
                range.formUnion(selectedRange)
            }
        }
        
        textView.setSelectedRange(range, affinity: affinity, stillSelecting: false)
    }
}
