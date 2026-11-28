import AppKit
import SwiftUI

struct MusicAppPicker: View {
    @Binding var selection: PlayerType

    var body: some View {
        if #available(macOS 26.0, *) {
            MusicAppTabControl(selection: $selection)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Music app")
        } else {
            Picker("Music app", selection: $selection) {
                Text("Spotify").tag(PlayerType.spotify)
                Text("Apple Music").tag(PlayerType.appleMusic)
                Text("Other player").tag(PlayerType.other)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.large)
        }
    }
}

@available(macOS 26.0, *)
private struct MusicAppTabControl: NSViewRepresentable {
    @Binding var selection: PlayerType

    func makeCoordinator() -> Coordinator {
        Coordinator(selection: $selection)
    }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl()
        control.segmentCount = PlayerType.allCases.count
        control.trackingMode = .selectOne
        control.segmentStyle = .automatic
        control.controlSize = .regular
        control.borderShape = .capsule
        control.segmentDistribution = .fit

        if #available(macOS 27.0, *) {
            control.role = .tabs
        }

        control.setLabel(String(localized: "Spotify"), forSegment: 0)
        control.setLabel(String(localized: "Apple Music"), forSegment: 1)
        control.setLabel(String(localized: "Other player"), forSegment: 2)
        control.target = context.coordinator
        control.action = #selector(Coordinator.selectionChanged(_:))
        control.selectedSegment = PlayerType.allCases.firstIndex(of: selection) ?? 0
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.selection = $selection
        control.selectedSegment = PlayerType.allCases.firstIndex(of: selection) ?? 0
    }

    @MainActor
    final class Coordinator: NSObject {
        var selection: Binding<PlayerType>

        init(selection: Binding<PlayerType>) {
            self.selection = selection
        }

        @objc func selectionChanged(_ sender: NSSegmentedControl) {
            guard PlayerType.allCases.indices.contains(sender.selectedSegment) else { return }
            selection.wrappedValue = PlayerType.allCases[sender.selectedSegment]
        }
    }
}
