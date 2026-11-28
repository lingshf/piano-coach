/// Minimal 2D geometry so the SVG display list can be built and tested without CoreGraphics.
public struct Point: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

public struct Rect: Sendable, Equatable {
    public var minX: Double
    public var minY: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        minX = x
        minY = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { minX + width }
    public var maxY: Double { minY + height }

    public func union(_ other: Rect) -> Rect {
        let x = min(minX, other.minX)
        let y = min(minY, other.minY)
        return Rect(x: x, y: y, width: max(maxX, other.maxX) - x, height: max(maxY, other.maxY) - y)
    }

    static func bounding(_ points: [Point]) -> Rect? {
        guard let first = points.first else { return nil }
        var lo = first
        var hi = first
        for point in points.dropFirst() {
            lo = Point(min(lo.x, point.x), min(lo.y, point.y))
            hi = Point(max(hi.x, point.x), max(hi.y, point.y))
        }
        return Rect(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y)
    }
}

/// Affine transform with the SVG matrix convention `(a b c d e f)`.
public struct Transform: Sendable, Equatable {
    public var a = 1.0, b = 0.0, c = 0.0, d = 1.0, e = 0.0, f = 0.0

    public static let identity = Transform()

    public init(a: Double = 1, b: Double = 0, c: Double = 0, d: Double = 1, e: Double = 0, f: Double = 0) {
        (self.a, self.b, self.c, self.d, self.e, self.f) = (a, b, c, d, e, f)
    }

    public static func translate(_ x: Double, _ y: Double) -> Transform { Transform(e: x, f: y) }
    public static func scale(_ x: Double, _ y: Double) -> Transform { Transform(a: x, d: y) }

    /// `self` applied after `inner` (SVG nesting: parent.concatenating(child)).
    public func concatenating(_ inner: Transform) -> Transform {
        Transform(
            a: a * inner.a + c * inner.b,
            b: b * inner.a + d * inner.b,
            c: a * inner.c + c * inner.d,
            d: b * inner.c + d * inner.d,
            e: a * inner.e + c * inner.f + e,
            f: b * inner.e + d * inner.f + f
        )
    }

    public func apply(_ p: Point) -> Point {
        Point(a * p.x + c * p.y + e, b * p.x + d * p.y + f)
    }

    /// Average scale factor, used for stroke widths and font sizes.
    public var scaleFactor: Double { (abs(a * d - b * c)).squareRoot() }
}

public enum PathElement: Sendable, Equatable {
    case move(Point)
    case line(Point)
    case quad(Point, control: Point)
    case cubic(Point, control1: Point, control2: Point)
    case close

    func transformed(by t: Transform) -> PathElement {
        switch self {
        case .move(let p): .move(t.apply(p))
        case .line(let p): .line(t.apply(p))
        case .quad(let p, let c): .quad(t.apply(p), control: t.apply(c))
        case .cubic(let p, let c1, let c2): .cubic(t.apply(p), control1: t.apply(c1), control2: t.apply(c2))
        case .close: .close
        }
    }

    var points: [Point] {
        switch self {
        case .move(let p), .line(let p): [p]
        case .quad(let p, let c): [p, c]
        case .cubic(let p, let c1, let c2): [p, c1, c2]
        case .close: []
        }
    }
}
