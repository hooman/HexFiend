import HexFiend

/// How a document looks: everything that the View menu changes.
///
/// The tabs of a window share these until somebody changes one of them in a second tab; `TabSettings` has the rules. A new window
/// begins with what was changed last, which ``Settings`` keeps.
struct ViewSettings: Equatable {
    /// How the bytes are shown. A document may have another text encoding.
    var style = HexStyle()
    /// Whether the map of the file is beside the bytes.
    var showsMap = true
    /// Whether there is a bar at the bottom.
    var showsStatus = true
    /// The panel in the inspector, or `nil` if it is closed. Each new window begins without it.
    ///
    /// One setting and not two: a tab that had another panel open for a moment must not remember that after closing it.
    var inspector: Session.Panel?
}
