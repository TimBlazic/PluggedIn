import Foundation
import Testing

@testable import PluggedInCore

struct FileHostRepositoryTests {
    private let fileURL = URL.temporaryDirectory.appending(path: "\(UUID())/hosts.json")

    @Test func startsEmpty() async throws {
        #expect(try await FileHostRepository(fileURL: fileURL).hosts().isEmpty)
    }

    @Test func keepsHostsBetweenLaunches() async throws {
        var host = Host.samples[0]
        host.wake = WakeSettings(macAddress: try #require(MACAddress("aa:bb:cc:00:11:22")), helper: UUID())
        try await FileHostRepository(fileURL: fileURL).save(host)
        #expect(try await FileHostRepository(fileURL: fileURL).hosts() == [host])
    }

    @Test func savingAgainReplaces() async throws {
        let repository = FileHostRepository(fileURL: fileURL)
        for host in Host.samples { try await repository.save(host) }
        var changed = Host.samples[0]
        changed.name = "Renamed"
        try await repository.save(changed)
        #expect(try await repository.hosts() == [changed] + Host.samples.dropFirst())
    }

    @Test func deletes() async throws {
        let repository = FileHostRepository(fileURL: fileURL)
        for host in Host.samples { try await repository.save(host) }
        try await repository.delete(Host.samples[1].id)
        #expect(try await repository.hosts() == Host.samples.filter { $0 != Host.samples[1] })
    }

    @Test func doesNotOverwriteAFileItCannotRead() async throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let damaged = Data("not json".utf8)
        try damaged.write(to: fileURL)
        let repository = FileHostRepository(fileURL: fileURL)
        await #expect(throws: (any Error).self) { try await repository.save(Host.samples[0]) }
        #expect(try Data(contentsOf: fileURL) == damaged)
    }
}
