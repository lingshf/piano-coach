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
    /// The measure being played (MEI id), from the demo position; it wins over `highlighted`, so a
    /// silent measure or an opening rest is still followed.
    var currentMeasureID: String?
    /// Measure number to show while no note is highlighted (the start of the chosen section).
    var restingMeasure: Int?
    var highlightColor: Color = .accentColor
    /// Follow the music; manual scrolling turns it off until the player taps Follow.
    @Binding var following: Bool

    private var target: ScoreFollowTarget? {
        let resting = restingMeasure.map { number in
            Set(score.mei.measureNumberByID.filter { $0.value == number }.keys)
        }
        return ScoreFollowTarget.find(
            in: score.pages, measure: currentMeasureID, notes: highlighted, resting: resting ?? [])
    }

    var body: some View {
        let target = target
        GeometryReader { geometry in
            let width = geometry.size.width
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 12) {
                        ForEach(Array(score.pages.enumerated()), id: \.offset) { index, page in
                            let follow = target?.page == index ? target?.follow : nil
                            ZStack(alignment: .topLeading) {
                                PageCanvas(
                                    page: page,
                                    width: width,
                                    highlighted: highlighted,
                                    matched: matched,
                                    follow: follow,
                                    measureNumber: target?.follow.measureIDs.first.flatMap {
                                        score.mei.measureNumberByID[$0]
                                    },
                                    pageNumber: index + 1,
                                    following: following,
                                    highlightColor: highlightColor
                                )
                                if let follow {
                                    FollowRegion(page: page, follow: follow, width: width)
                                }
                            }
                            .id("page-\(index)")
                        }
                    }
                }
                .accessibilityIdentifier("scoreScroll")
                .onManualScroll { following = false }
                .onAppear { if following, target != nil { scrollToFollow(proxy) } }
                // The page and the layout width are part of the key: the same rectangle on another
                // page, or after a relayout, is somewhere else in the scroll view.
                .onChange(of: FollowKey(target: target, width: width)) { _, key in
                    guard following, key.target != nil else { return }
                    scrollToFollow(proxy)
                }
                .onChange(of: following) { _, isFollowing in
                    guard isFollowing, target != nil else { return }
                    scrollToFollow(proxy)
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

    /// Scrolls after the update that moved the anchor has been laid out, unless the player has
    /// scrolled away in the meantime.
    private func scrollToFollow(_ proxy: ScrollViewProxy) {
        Task { @MainActor in
            guard following else { return }
            withAnimation(.easeInOut(duration: 0.3)) {
                proxy.scrollTo(FollowAnchor.id, anchor: .top)
            }
        }
    }
}

private struct FollowKey: Equatable {
    let target: ScoreFollowTarget?
    let width: Double
}

private enum FollowAnchor {
    static let id = "follow"
}

/// The region kept in view (the current system and the next one, with a margin), laid out as a real
/// child of the page so scrollTo finds its position.
private struct FollowRegion: View {
    let page: ScorePage
    let follow: ScoreFollow
    let width: Double

    var body: some View {
        let scale = page.viewBox.width > 0 ? width / page.viewBox.width : 1
        let pageHeight = page.viewBox.height * scale
        let height = min(pageHeight, follow.view.height * scale + 16)
        let top = min(max(0, follow.view.minY * scale - 12), pageHeight - height)
        VStack(spacing: 0) {
            Color.clear.frame(width: width, height: top)
            Color.clear.frame(width: width, height: height).id(FollowAnchor.id)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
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
    let pageNumber: Int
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
                RoundedRectangle(cornerRadius: 6)
                    .fill(highlightColor.opacity(0.07))
                    .stroke(highlightColor.opacity(0.35), lineWidth: 1)
                    .frame(width: follow.highlight.width * scale + 8, height: follow.highlight.height * scale + 8)
                    .offset(x: follow.highlight.minX * scale - 4, y: follow.highlight.minY * scale - 4)
                    .accessibilityElement()
                    .accessibilityIdentifier("currentMeasure")
                    .accessibilityLabel("\(measureNumber.map { "Measure \($0)" } ?? "Measure"), page \(pageNumber)")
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
