import AppKit
import HexFiend

/// How a window looks, besides the settings that all windows share.
///
/// All tabs of a window have the same one. So switching between them changes the bytes and nothing around them. A tab that joins a
/// window takes over the look of that window, and one that leaves keeps a copy.
@Observable
final class WindowLook {
    var showsInspector = false
    /// The panel that the inspector shows, or showed last.
    var panel = Session.Panel.data
    /// How wide the inspector is when it opens. For an open one, this is only a record.
    var inspectorWidth = DocumentView.usualInspectorWidth

    /// As wide as somebody made the inspector with the divider. It can be wider than that, to fill an empty margin beside the bytes.
    @ObservationIgnored var chosenInspectorWidth = DocumentView.usualInspectorWidth

    /// How somebody wants the bytes, even if the screen has no room for that at the moment.
    struct Place {
        /// How many bytes a line had when it was as many as fit, or 0 if that was not the case yet.
        var columns: Int
        var width: CGFloat
        var x: CGFloat
    }
    /// The last place, and the frame that came of it. As long as nobody changes that frame, the place still counts. So a window that
    /// had to move or to shorten its lines goes back when the reason for that is gone: whatever somebody switches on and off again,
    /// everything is as before.
    @ObservationIgnored var last: (place: Place, frame: NSRect)?

    /// How the bytes were before full screen. It is there from the moment when the window begins to grow until it is back, which is
    /// longer than the window's style says.
    @ObservationIgnored var beforeFullScreen: (place: Place, columns: Int, style: HexStyle)?

    func copy() -> WindowLook {
        let copy = WindowLook()
        (copy.showsInspector, copy.panel) = (showsInspector, panel)
        (copy.inspectorWidth, copy.chosenInspectorWidth) = (inspectorWidth, chosenInspectorWidth)
        return copy
    }
}
