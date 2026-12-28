import DesignSystem
import SwiftUI

struct GestureHelp: View {
    let desktop: DesktopShortcuts

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("On the picture") {
                    LabeledContent("Click", value: "Tap")
                    LabeledContent("Drag", value: "Move one finger")
                }
                Section("Outside the picture") {
                    LabeledContent("Move the pointer", value: "Move one finger")
                    LabeledContent("Click", value: "Tap")
                    LabeledContent("Drag", value: "Hold, then move")
                }
                Section("Everywhere") {
                    LabeledContent("Right click", value: "Tap with two fingers")
                    LabeledContent("Scroll", value: "Move two fingers")
                    LabeledContent("Zoom and move the picture", value: "Pinch")
                }
                Section("Swipe with three fingers") {
                    LabeledContent(desktop.previous.name, value: "Right")
                    LabeledContent(desktop.next.name, value: "Left")
                    LabeledContent(desktop.overview.name, value: "Up")
                    LabeledContent(desktop.windows.name, value: "Down")
                }
            }
            .navigationTitle("Gestures")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    SheetAction("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    GestureHelp(desktop: DesktopShortcuts(for: .macOS))
}
