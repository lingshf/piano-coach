import Foundation

/// A piece from the private `lingshf/scores` repo with the score file it is read from, in place.
public struct PrivatePiece: Sendable, Hashable {
    public var piece: LibraryPiece
    public var url: URL

    /// The library and history id, as on Windows: `private:<id>`.
    public var id: String { PrivateLibrary.idPrefix + piece.id }
}

public enum PrivateLibraryError: Error, Equatable, Sendable {
    /// The checkout has no readable `catalog.json`.
    case unreadable(String)
    /// The checkout's levels or tags differ from the app's library.
    case vocabulary
    /// A piece is not marked "private", reuses a built-in id or points outside the checkout.
    case piece(String)
}

/// Pieces from a local checkout of the private `lingshf/scores` repo (docs/ux.md Library): read in place,
/// never copied into the app or its builds. The checkout's `catalog.json` uses the library format (D12) with
/// the same levels and tags as the built-in catalog; each piece's `file` is relative to the checkout.
public enum PrivateLibrary {
    public static let catalogFile = "catalog.json"
    public static let idPrefix = "private:"

    /// The private pieces under `root` whose file exists. Throws when the catalog cannot be read, its levels or
    /// tags differ from `shared`, or a piece is not "private", reuses a built-in id (`shared`'s or `builtInIds`)
    /// or points outside the checkout. A piece whose file is missing is skipped.
    public static func load(root: URL, shared: LibraryCatalog, builtInIds: Set<String> = []) throws
        -> [PrivatePiece]
    {
        let root = root.standardizedFileURL
        let catalog: LibraryCatalog
        do {
            catalog = try LibraryCatalog.parse(Data(contentsOf: root.appending(path: catalogFile)))
        } catch {
            throw PrivateLibraryError.unreadable(String(describing: error))
        }
        guard catalog.levels.map(\.level) == shared.levels.map(\.level),
            catalog.levels.map(\.name) == shared.levels.map(\.name), vocabulary(catalog) == vocabulary(shared)
        else {
            throw PrivateLibraryError.vocabulary
        }
        let builtIn = builtInIds.union(shared.pieces.map(\.id))
        let inside = root.path(percentEncoded: false).trimmingSuffix("/") + "/"
        return try catalog.pieces.compactMap { piece in
            guard let path = piece.file, !path.hasPrefix("/"), piece.source == "private", !builtIn.contains(piece.id)
            else {
                throw PrivateLibraryError.piece(piece.id)
            }
            let url = root.appending(path: path).standardizedFileURL
            guard url.path(percentEncoded: false).hasPrefix(inside) else {
                throw PrivateLibraryError.piece(piece.id)
            }
            return FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
                ? PrivatePiece(piece: piece, url: url) : nil
        }
    }

    private static func vocabulary(_ catalog: LibraryCatalog) -> Set<String> {
        Set(catalog.facets.flatMap { facet in facet.values.map { "\(facet.id)/\($0.id)" } })
    }
}

extension String {
    fileprivate func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
