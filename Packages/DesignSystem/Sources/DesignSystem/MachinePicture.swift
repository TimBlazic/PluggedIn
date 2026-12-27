import PluggedInCore
import SwiftUI

/// The picture of a computer. The name is always next to it, so VoiceOver skips it.
public struct MachinePicture: View {
    private let kind: MachineKind
    private let isAsleep: Bool

    public init(_ kind: MachineKind, isAsleep: Bool = false) {
        self.kind = kind
        self.isAsleep = isAsleep
    }

    public var body: some View {
        // The pictures are in the app, because its main bundle is the only one every package can reach.
        Image("Machines/\(kind == .iMac && isAsleep ? "imac-asleep" : kind.rawValue)", bundle: .main)
            .resizable()
            .aspectRatio(880 / 712, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

/// The card behind a computer. In dark mode a soft light keeps dark machines visible.
public struct CardBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    private let isLightCentered: Bool

    /// - Parameter isLightCentered: Puts the light in the middle, for a card with the picture above its name.
    public init(isLightCentered: Bool = false) {
        self.isLightCentered = isLightCentered
    }

    public var body: some View {
        if colorScheme == .dark {
            Canvas { context, size in
                let bounds = CGRect(origin: .zero, size: size)
                context.fill(Path(bounds), with: .color(Color(hex: 0x232428)))
                context.clip(to: Path(bounds))
                context.translateBy(x: isLightCentered ? size.width / 2 : 66, y: size.height / 2)
                context.scaleBy(x: 130.0 / 110, y: 1)
                context.fill(
                    Path(ellipseIn: CGRect(x: -110, y: -110, width: 220, height: 220)),
                    with: .radialGradient(
                        Gradient(colors: [Color(hex: 0x4A4C52), Color(hex: 0x232428)]),
                        center: .zero,
                        startRadius: 0,
                        endRadius: 110
                    )
                )
            }
        } else {
            Rectangle().fill(.quietFill)
        }
    }
}
