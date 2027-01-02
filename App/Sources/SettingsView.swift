import AppKit
import HexFiend
import SwiftUI

/// The panes of the settings window, with their buttons in the toolbar.
final class SettingsController: NSTabViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        tabStyle = .toolbar
        addPane(String(localized: "General"), "gearshape", GeneralSettings())
        addPane(String(localized: "Appearance"), "textformat", AppearanceSettings())
    }

    private func addPane(_ title: String, _ symbol: String, _ content: some View) {
        let controller = NSHostingController(rootView: content.frame(width: 480).fixedSize())
        // The window gets as tall as the pane.
        controller.sizingOptions = .preferredContentSize
        controller.title = title
        let item = NSTabViewItem(viewController: controller)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        addTabViewItem(item)
    }
}

private struct GeneralSettings: View {
    @Bindable private var settings = Settings.shared

    var body: some View {
        Form {
            Picker("Open files for", selection: $settings.openingMode) {
                ForEach(HexEditor.Mode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle("Keep bookmarks when a file is closed", isOn: $settings.keepsBookmarks)
            Toggle("Choose a template that suits the file", isOn: $settings.choosesTemplates)
            Toggle("Guess the text encoding", isOn: $settings.guessesEncoding)
            LabeledContent("Templates") {
                Button("Open Folder") { TemplateStore.shared.showUserFolder() }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AppearanceSettings: View {
    private let settings = Settings.shared

    /// Shows what was chosen last, and sets it in all windows.
    private func everywhere<Value: Equatable>(_ setting: WritableKeyPath<ViewSettings, Value>) -> Binding<Value> {
        Binding {
            settings.latest[keyPath: setting]
        } set: {
            settings.setEverywhere(setting, to: $0)
        }
    }

    private static let fonts: [String] = {
        let names = NSFontManager.shared.availableFontNames(with: .fixedPitchFontMask) ?? []
        // One entry per family is enough; the view needs no bold.
        return Set(names.compactMap { NSFont(name: $0, size: 12)?.familyName }).filter { !$0.hasPrefix(".") }.sorted()
    }()

    var body: some View {
        Form {
            Section {
                Picker("Font", selection: everywhere(\.style.fontName)) {
                    Text("System").tag(String?.none)
                    ForEach(Self.fonts, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                Stepper(value: everywhere(\.style.fontSize), in: 6...48) {
                    LabeledContent("Size", value: settings.latest.style.fontSize, format: .number)
                }
                Picker("Text encoding", selection: everywhere(\.style.encodingID)) {
                    ForEach(TextEncoding.all) { Text($0.localizedName).tag($0.id) }
                }
            }
            Section {
                Picker("Color bytes", selection: everywhere(\.style.byteColors)) {
                    ForEach(ByteColors.allCases) { Text(String(localized: $0.title)).tag($0) }
                }
                Picker("Zeros", selection: everywhere(\.style.zeros)) {
                    Text("Like other bytes").tag(HexStyle.ZeroStyle.normal)
                    Text("Gray").tag(HexStyle.ZeroStyle.dimmed)
                    Text("Hidden").tag(HexStyle.ZeroStyle.hidden)
                }
                Toggle("Changed bytes in red", isOn: everywhere(\.style.showsEdits))
                Toggle("Map of the file", isOn: everywhere(\.showsMap))
            }
            Section {
                HexEditorView(Self.sample).hexStyle(settings.latest.style).frame(height: 90)
            }
            Button("Restore Defaults") { settings.setEverywhere(\.style, to: HexStyle()) }
        }
        .formStyle(.grouped)
    }

    private static let sample = HexEditor(
        ByteRope([0x89] + Array("PNG\r\n\u{1A}\n".utf8) + [0, 0, 0, 13] + Array("IHDR".utf8) + Array(0...255)),
        mode: .readOnly)
}

extension ByteColors {
    var title: String.LocalizationValue {
        switch self {
        case .none: "None"
        case .kind: "By Kind"
        case .spectrum: "Spectrum"
        case .temperature: "Temperature"
        }
    }
}

extension Inspection {
    var title: String {
        switch self {
        case .int8, .int16, .int24, .int32, .int64, .int128: "Int\(rawValue.dropFirst(3))"
        case .uint8, .uint16, .uint24, .uint32, .uint64, .uint128: "UInt\(rawValue.dropFirst(4))"
        case .float16, .float32, .float64: "Float\(rawValue.dropFirst(5))"
        case .bfloat16: "BFloat16"
        case .float8E4M3: "Float8 E4M3"
        case .float8E5M2: "Float8 E5M2"
        case .decimal64BID: "Decimal64 BID"
        case .decimal64DPD: "Decimal64 DPD"
        case .decimal128BID: "Decimal128 BID"
        case .decimal128DPD: "Decimal128 DPD"
        case .uleb128: "ULEB128"
        case .sleb128: "SLEB128"
        case .binary: String(localized: "Bits")
        case .uuid: "UUID"
        case .unixTime32: String(localized: "Unix Time, 32 Bits")
        case .unixTime64: String(localized: "Unix Time, 64 Bits")
        case .macTime: String(localized: "HFS+ Time")
        case .cocoaTime: String(localized: "Cocoa Time")
        case .fileTime: String(localized: "Windows Time")
        case .dosTime: String(localized: "DOS Time")
        }
    }
}
