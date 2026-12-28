import DesignSystem
import PluggedInCore
import SwiftUI

struct CommandsScreen: View {
    @State private var model: CommandsModel
    @State private var edited: SavedCommand?
    private let platform: HostPlatform

    init(runner: HostRunner, store: SavedCommandStore) {
        platform = runner.host.platform
        _model = State(initialValue: CommandsModel(runner: runner, store: store))
    }

    var body: some View {
        List {
            ForEach(model.commands) { command in
                Button {
                    model.tap(command)
                } label: {
                    Label(command.name, systemImage: "play")
                }
                .swipeActions {
                    Button("Delete", role: .destructive) { Task { await model.delete(command) } }
                        .tint(.red)
                    Button("Edit") { edited = command }.tint(.gray)
                }
                .contextMenu {
                    Button("Edit", systemImage: "pencil") { edited = command }
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        Task { await model.delete(command) }
                    }
                }
            }
        }
        .overlay {
            if model.commands.isEmpty {
                ContentUnavailableView(
                    "No saved commands",
                    systemImage: "terminal",
                    description: Text("Save a script you run often and start it with one tap.")
                )
            }
        }
        .navigationTitle("Commands")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Add command", systemImage: "plus") {
                edited = SavedCommand(hostID: model.hostID, name: "", script: "")
            }
        }
        .task { await model.load() }
        .sheet(item: $edited) { command in
            CommandEditor(command: command, platform: platform, save: model.save)
        }
        .commandOutput(of: model)
        .alert(
            model.pending.map { "Run \($0.name)?" } ?? "",
            isPresented: Binding(isPresenting: $model.pending),
            presenting: model.pending
        ) { command in
            Button("Cancel", role: .cancel) {}
            Button("Run") { model.start(command) }
        } message: { _ in
            Text("It runs on \(model.hostName).")
        }
        .alert($model.notice)
    }
}

extension View {
    /// Shows the running command and then its output.
    func commandOutput(of model: CommandsModel) -> some View {
        sheet(isPresented: Binding(get: { model.run != nil }, set: { if !$0 { model.dismissRun() } })) {
            CommandOutputView(model: model)
        }
    }
}

private struct CommandEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var command: SavedCommand
    let platform: HostPlatform
    let save: (SavedCommand) async -> Bool

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $command.name)
                Section {
                    TextField("Script", text: $command.script, axis: .vertical)
                        .lineLimit(5...20)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        // Smart quotes and dashes would change what the script means.
                        .keyboardType(.asciiCapable)
                } footer: {
                    Text(
                        platform == .windows
                            ? "Written in PowerShell. Don't put passwords in it."
                            : "Written for sh. Don't put passwords in it."
                    )
                }
                Toggle("Ask before running", isOn: $command.asksFirst).tint(.statusOn)
            }
            .navigationTitle(command.name.isEmpty ? "Command" : command.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetAction("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    SheetAction("Save", systemImage: "checkmark") {
                        Task { if await save(command) { dismiss() } }
                    }
                    .disabled(isIncomplete)
                }
            }
        }
    }

    private var isIncomplete: Bool {
        [command.name, command.script].contains { $0.allSatisfy(\.isWhitespace) }
    }
}

private struct CommandOutputView: View {
    let model: CommandsModel

    var body: some View {
        NavigationStack {
            Group {
                switch model.run?.state {
                case .running, nil: ProgressView("Running…")
                case .stopped:
                    ContentUnavailableView(
                        "Stopped waiting",
                        systemImage: "stop.circle",
                        description: Text("The command may still be running on \(model.hostName).")
                    )
                case .failed(let problem):
                    ProblemView(problem: problem) {
                        if let command = model.run?.command { model.start(command) }
                    }
                case .finished(let output, let exitStatus, let isCut):
                    FinishedOutput(output: output, exitStatus: exitStatus, isCut: isCut)
                }
            }
            .navigationTitle(model.run?.command.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if model.run?.state == .running {
                        SheetAction("Stop", systemImage: "stop.fill") { model.stop() }
                    } else {
                        SheetAction("Done", systemImage: "checkmark") { model.dismissRun() }
                    }
                }
            }
        }
    }
}

private struct FinishedOutput: View {
    let output: String
    let exitStatus: Int?
    let isCut: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Label(status, systemImage: exitStatus == 0 ? "checkmark.circle" : "xmark.circle")
                if isCut {
                    Text("Only the end of the output is shown.")
                        .foregroundStyle(.secondary)
                }
                Text(verbatim: output.isEmpty ? "No output" : output)
                    .font(.footnote.monospaced())
                    .foregroundStyle(output.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }

    private var status: String {
        switch exitStatus {
        case 0: "Finished"
        case let status?: "Ended with status \(status)"
        case nil: "Ended without a status"
        }
    }
}
