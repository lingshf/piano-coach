import ScoreCore
import SwiftUI

/// Draws Verovio pages with SwiftUI Canvas, highlights the current notes and measure, and keeps the
/// current system and the next one in view until the player scrolls away.
struct ScoreView: View {
    let score: LoadedScore
    /// Notes under the cursor (practice) or sounding (demo).
    var highlighted: Set<String> = []
    /// Notes already played correctly in the current event.
    var matched: Set<String> = []
    /// Measure number to show while no note is highlighted (the start of the chosen section).
    var restingMeasure: Int?
    var highlightColor: Color = .accentColor
    /// Follow the music; manual scrolling turns it off until the player taps Follow.
    @Binding var following: Bool

    private var target: (page: Int, follow: ScoreFollow)? {
        let measures: Set<String>
        if highlighted.isEmpty {
            guard let restingMeasure else { return nil }
            measures = Set(score.mei.measureNumberByID.filter { $0.value == restingMeasure }.keys)
        } else {
            measures = []
        }
        for (index, page) in score.pages.enumerated() {
            if let follow = highlighted.isEmpty ? page.follow(measures: measures) : page.follow(highlighted) {
                return (index, follow)
            }
        }
        return nil
    }

    var body: some View {
        let target = target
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
                                follow: target?.page == index ? target?.follow : nil,
                                measureNumber: target?.follow.measureIDs.first.flatMap {
                                    score.mei.measureNumberByID[$0]
                                },
                                following: following,
                                highlightColor: highlightColor
                            )
                            .id("page-\(index)")
                        }
                    }
                }
                .accessibilityIdentifier("scoreScroll")
                .onManualScroll { following = false }
                .onChange(of: target?.follow.view) { _, view in
                    guard following, view != nil else { return }
                    withAnimation(.easeInOut(duration: 0.3)) {
                        proxy.scrollTo(FollowAnchor.id, anchor: .top)
                    }
                }
                .onChange(of: following) { _, isFollowing in
                    guard isFollowing, target != nil else { return }
                    withAnimation(.easeInOut(duration: 0.3)) {
                        proxy.scrollTo(FollowAnchor.id, anchor: .top)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !following, target != nil {
                        Button {
                            following = true
                        } label: {
                            Label("Follow", systemImage: "location.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(12)
                        .accessibilityIdentifier("followButton")
                    }
                }
            }
        }
    }
}

private enum FollowAnchor {
    static let id = "follow"
}

extension View {
    /// Calls `action` when the player drags the scroll view (not when it scrolls programmatically).
    fileprivate func onManualScroll(_ action: @escaping () -> Void) -> some View {
        modifier(ManualScroll(action: action))
    }
}

private struct ManualScroll: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            content.onScrollPhaseChange { _, phase in
                if phase == .interacting { action() }
            }
        } else {
            content.simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in action() })
        }
    }
}

private struct PageCanvas: View {
    let page: ScorePage
    let width: Double
    let highlighted: Set<String>
    let matched: Set<String>
    /// The current measure when it is on this page.
    let follow: ScoreFollow?
    let measureNumber: Int?
    let following: Bool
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
        .accessibilityHidden(true)
        .background(alignment: .topLeading) {
            if let follow {
                // The region kept in view: the current system and the next one, with a margin. Placed with
                // padding, not offset, because scrollTo uses the layout frame.
                Color.clear
                    .frame(width: width, height: follow.view.height * scale + 16)
                    .id(FollowAnchor.id)
                    .padding(.top, max(0, follow.view.minY * scale - 12))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                RoundedRectangle(cornerRadius: 6)
                    .fill(highlightColor.opacity(0.07))
                    .stroke(highlightColor.opacity(0.35), lineWidth: 1)
                    .frame(width: follow.highlight.width * scale + 8, height: follow.highlight.height * scale + 8)
                    .offset(x: follow.highlight.minX * scale - 4, y: follow.highlight.minY * scale - 4)
                    .accessibilityElement()
                    .accessibilityIdentifier("currentMeasure")
                    .accessibilityLabel(measureNumber.map { "Measure \($0)" } ?? "Measure")
                    .accessibilityValue(following ? "Following" : "Not following")
            }
        }
        .overlay(alignment: .topLeading) {
            if let cursor = cursorRect {
                RoundedRectangle(cornerRadius: 4)
                    .fill(highlightColor.opacity(0.15))
                    .frame(width: cursor.width * scale + 12, height: cursor.height * scale + 12)
                    .offset(x: cursor.minX * scale - 6, y: cursor.minY * scale - 6)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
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
