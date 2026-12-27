import SwiftUI

struct GestureHelp: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Touch") {
                    LabeledContent("Click", value: "Tap")
                    LabeledContent("Drag", value: "Move one finger")
                }
                Section("Trackpad") {
                    LabeledContent("Move the pointer", value: "Move one finger")
                    LabeledContent("Click", value: "Tap")
                    LabeledContent("Drag", value: "Hold, then move")
                }
                Section("Both") {
                    LabeledContent("Right click", value: "Tap with two fingers")
                    LabeledContent("Scroll", value: "Move two fingers")
                    LabeledContent("Zoom", value: "Pinch")
                    LabeledContent("Move the picture", value: "Move three fingers")
                }
            }
            .navigationTitle("Gestures")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    GestureHelp()
}
