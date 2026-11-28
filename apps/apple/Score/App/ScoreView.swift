import ScoreCore
import SwiftUI

/// Draws Verovio pages with SwiftUI Canvas, highlights notes and keeps the cursor in view.
struct ScoreView: View {
    let score: LoadedScore
    /// Notes under the cursor (practice) or sounding (demo).
    var highlighted: Set<String> = []
    /// Notes already played correctly in the current event.
    var matched: Set<String> = []
    var highlightColor: Color = .accentColor

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 12) {
                        ForEach(Array(score.pages.enumerated()), id: \.offset) { index, page in
                            PageCanvas(
                                page: page,
                                width: width,
                                highlighted: highlighted,
                                matched: matched,
                                highlightColor: highlightColor
                            )
                            .id("page-\(index)")
                        }
                    }
                }
                .onChange(of: highlighted) { _, ids in
                    guard !ids.isEmpty else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(CursorAnchor.id, anchor: UnitPoint(x: 0.5, y: 0.35))
                    }
                }
            }
        }
    }
}

private enum CursorAnchor {
    static let id = "cursor"
}

private struct PageCanvas: View {
    let page: ScorePage
    let width: Double
    let highlighted: Set<String>
    let matched: Set<String>
    let highlightColor: Color

    private var scale: Double { page.viewBox.width > 0 ? width / page.viewBox.width : 1 }

    var body: some View {
        let height = page.viewBox.height * scale
        Canvas { context, _ in
            context.scaleBy(x: scale, y: scale)
            for item in page.items {
                let color: Color
                if let id = item.noteID, matched.contains(id) {
                    color = .green
                } else if let id = item.noteID, highlighted.contains(id) {
                    color = highlightColor
                } else {
                    color = .primary
                }
                draw(item, in: &context, color: color)
            }
        }
        .frame(width: width, height: height)
        .overlay(alignment: .topLeading) {
            if let cursor = cursorRect {
                RoundedRectangle(cornerRadius: 4)
                    .fill(highlightColor.opacity(0.15))
                    .frame(width: cursor.width * scale + 12, height: cursor.height * scale + 12)
                    .offset(x: cursor.minX * scale - 6, y: cursor.minY * scale - 6)
                    .id(CursorAnchor.id)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityHidden(true)
    }

    private var cursorRect: Rect? {
        var result: Rect?
        for id in highlighted {
            guard let bounds = page.noteBounds[id] else { continue }
            result = result.map { $0.union(bounds) } ?? bounds
        }
        return result
    }

    private func draw(_ item: DisplayItem, in context: inout GraphicsContext, color: Color) {
        switch item.content {
        case .shape(let elements, let fill, let strokeWidth):
            let path = Path(elements)
            if fill {
                context.fill(path, with: .color(color))
            }
            if strokeWidth > 0 {
                context.stroke(path, with: .color(color), lineWidth: strokeWidth)
            }
        case .text(let string, let position, let fontSize, let anchor, let italic, let bold):
            var font = Font.system(size: fontSize, design: .serif)
            if italic { font = font.italic() }
            if bold { font = font.bold() }
            let unit: UnitPoint =
                switch anchor {
                case .start: .bottomLeading
                case .middle: .bottom
                case .end: .bottomTrailing
                }
            context.draw(
                Text(string).font(font).foregroundStyle(color), at: CGPoint(x: position.x, y: position.y), anchor: unit)
        }
    }
}

extension Path {
    init(_ elements: [PathElement]) {
        self.init()
        for element in elements {
            switch element {
            case .move(let p): move(to: CGPoint(x: p.x, y: p.y))
            case .line(let p): addLine(to: CGPoint(x: p.x, y: p.y))
            case .quad(let p, let c): addQuadCurve(to: CGPoint(x: p.x, y: p.y), control: CGPoint(x: c.x, y: c.y))
            case .cubic(let p, let c1, let c2):
                addCurve(
                    to: CGPoint(x: p.x, y: p.y), control1: CGPoint(x: c1.x, y: c1.y),
                    control2: CGPoint(x: c2.x, y: c2.y))
            case .close: closeSubpath()
            }
        }
    }
}
