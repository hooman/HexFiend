import SwiftUI

/// The column beside the bytes, with one panel at a time.
struct InspectorView: View {
    @Bindable var session: Session

    var body: some View {
        VStack(spacing: 0) {
            Picker("Panel", selection: $session.panel) {
                ForEach(Session.Panel.allCases) { panel in
                    Image(systemName: panel.symbol).help(panel.title).accessibilityLabel(panel.title).tag(panel)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)
            Divider()
            switch session.panel {
            case .data: DataPanel(session: session)
            case .template: TemplatePanel(session: session, template: session.template)
            case .bookmarks: BookmarksPanel(session: session)
            case .results: ResultsPanel(session: session)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

extension Session.Panel {
    var title: String {
        switch self {
        case .data: String(localized: "Data Inspector")
        case .template: String(localized: "Template")
        case .bookmarks: String(localized: "Bookmarks")
        case .results: String(localized: "Search Results")
        }
    }

    var symbol: String {
        switch self {
        case .data: "number"
        case .template: "list.bullet.indent"
        case .bookmarks: "bookmark"
        case .results: "text.magnifyingglass"
        }
    }
}
