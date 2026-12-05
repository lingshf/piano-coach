/// The report's best-ever note (docs/ux.md Navigation, "Report"): how this practice's stars compare with the
/// profile's best for the same piece before it (R9.4). It only reads stars; it never changes them.
public struct ReportBest: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// The profile had not practised this piece before.
        case first
        /// More stars than any earlier practice of the piece.
        case newBest
        /// As many stars as the earlier best.
        case matched
        /// Fewer stars than the earlier best.
        case below
    }

    /// This practice's stars.
    public let stars: Int
    /// The best before this practice; 0 when there was none.
    public let previousBest: Int
    public let kind: Kind

    /// The best stars after this practice.
    public var best: Int { max(stars, previousBest) }

    /// These stars beat everything before them (R9): a first practice with stars counts too.
    public var isNewBest: Bool { stars > previousBest }

    public init(stars: Int, previousBest: Int, practisedBefore: Bool) {
        self.stars = stars
        self.previousBest = previousBest
        if !practisedBefore {
            kind = .first
        } else if stars > previousBest {
            kind = .newBest
        } else if stars == previousBest {
            kind = .matched
        } else {
            kind = .below
        }
    }

    /// Compares `stars` with the profile's `earlier` entries for `scoreId`, saved before this practice.
    public init(stars: Int, earlier entries: [HistoryEntry], scoreId: String) {
        self.init(
            stars: stars,
            previousBest: Stars.best(in: entries, scoreId: scoreId),
            practisedBefore: entries.contains { $0.scoreId == scoreId })
    }
}
