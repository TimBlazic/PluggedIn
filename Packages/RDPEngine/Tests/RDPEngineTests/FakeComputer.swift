import Foundation
import PluggedInCore

/// A tunnel to a computer that gives one answer to the first message, or none.
func fakeComputer(answer: [UInt8]?) -> FakeTunnel {
    let tunnel = FakeTunnel()
    Task {
        guard await tunnel.receiveOnComputer() != nil, let answer else { return }
        tunnel.sendFromComputer(Data(answer))
    }
    return tunnel
}
