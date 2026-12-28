import DesignSystem
import PluggedInCore
import SwiftUI

/// Lets the owner change a computer's picture. A tap saves at once and leaves the sheet open for comparing.
struct PicturePicker: View {
    let hostID: Host.ID

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var hasSavingFailed = false

    var body: some View {
        NavigationStack {
            pictures
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                }
        }
        .alert("Couldn't save the picture", isPresented: $hasSavingFailed) {}
    }

    private var pictures: some View {
        ScrollView {
            if let host = model.hosts.first(where: { $0.id == hostID }) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Choose a picture")
                        .textRole(.stepTitle)
                        .foregroundStyle(.ink)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.vertical, 14)
                    automatic(for: host)
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(host.platform.machineKinds, id: \.self) { cell($0, for: host) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
        }
        .background(.page)
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(spacing: 10), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    private func automatic(for host: Host) -> some View {
        choice(nil, for: host) {
            HStack(spacing: 14) {
                if !typeSize.isAccessibilitySize {
                    MachinePicture(host.machine ?? host.platform.machineKinds[0]).frame(width: 100)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Automatic").textRole(.cardName).foregroundStyle(.ink)
                    Text(host.machine.map { "Found: \($0.name)" } ?? "Couldn't tell, so this is a guess")
                        .textRole(.status)
                        .foregroundStyle(.cardText)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 100)
            .background { CardBackground() }
        }
    }

    private func cell(_ kind: MachineKind, for host: Host) -> some View {
        choice(kind, for: host) {
            VStack(spacing: 4) {
                MachinePicture(kind).frame(width: 138)
                Text(kind.name).textRole(.pictureName).foregroundStyle(.ink)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 164)
            .background { CardBackground(isLightCentered: true) }
        }
    }

    private func choice(
        _ kind: MachineKind?,
        for host: Host,
        @ViewBuilder label: () -> some View
    ) -> some View {
        let isSelected = host.chosenMachine == kind
        return Button {
            Task { await choose(kind) }
        } label: {
            label()
                .clipShape(.rect(cornerRadius: 28))
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 28).strokeBorder(.ink, lineWidth: 2.5)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected { Checkmark().padding(12) }
                }
                .contentShape(.rect(cornerRadius: 28))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func choose(_ kind: MachineKind?) async {
        do {
            try await model.choosePicture(kind, for: hostID)
        } catch {
            hasSavingFailed = true
        }
    }
}

private struct Checkmark: View {
    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.onInk)
            .frame(width: 26, height: 26)
            .background(.ink, in: .circle)
            .accessibilityHidden(true)
    }
}

#if DEBUG
    #Preview {
        @Previewable @State var model = AppModel(dependencies: .demo())
        PicturePicker(hostID: Host.samples[0].id)
            .environment(model)
            .task { try? await model.load() }
    }
#endif
