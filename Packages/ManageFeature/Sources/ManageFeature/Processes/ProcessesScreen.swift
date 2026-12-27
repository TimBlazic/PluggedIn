import SwiftUI

struct ProcessesScreen: View {
    @State private var model: ProcessesModel

    init(runner: HostRunner) {
        _model = State(initialValue: ProcessesModel(runner: runner))
    }

    var body: some View {
        content
            .navigationTitle("Processes")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $model.search, prompt: "Name or number")
            .toolbar {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort by", selection: $model.order) {
                        ForEach(ProcessOrder.allCases) { Text($0.rawValue) }
                    }
                }
            }
            .task { await model.refresh() }
            .alert(
                model.pending.map { "\($0.force ? "Force quit" : "Quit") \($0.process.displayName)?" } ?? "",
                isPresented: Binding(isPresenting: $model.pending),
                presenting: model.pending
            ) { request in
                Button("Cancel", role: .cancel) {}
                Button(request.force ? "Force Quit" : "Quit", role: .destructive) {
                    Task { await model.end(request) }
                }
            } message: { _ in
                Text(
                    "Unsaved work may be lost. Ending a part of the system can make the computer unreachable."
                )
            }
            .administratorPrompt(
                isPresented: Binding(isPresenting: $model.needsPassword),
                hostName: model.hostName
            ) { [request = model.needsPassword] password in
                guard let request else { return }
                Task { await model.end(request, password: password) }
            }
            .alert($model.notice)
    }

    @ViewBuilder
    private var content: some View {
        if let problem = model.problem {
            ProblemView(problem: problem) { Task { await model.refresh() } }
        } else if model.all == nil {
            ProgressView("Loading processes…")
        } else {
            list
        }
    }

    private var list: some View {
        List {
            Section {
                ForEach(model.visible) { process in
                    ProcessRow(process: process, canAskToQuit: model.canAskToQuit) { force in
                        model.pending = .init(process: process, force: force)
                    }
                }
            } footer: {
                if !model.canAskToQuit {
                    Text("Windows can't ask a program to quit over SSH, only end it.")
                }
            }
        }
        .refreshable { await model.refresh() }
        .overlay {
            if model.visible.isEmpty { ContentUnavailableView.search(text: model.search) }
        }
    }
}

private struct ProcessRow: View {
    let process: RemoteProcess
    let canAskToQuit: Bool
    let end: (_ force: Bool) -> Void

    var body: some View {
        Menu {
            if canAskToQuit {
                Button("Quit", systemImage: "xmark") { end(false) }
            }
            Button("Force Quit", systemImage: "xmark.octagon", role: .destructive) { end(true) }
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(verbatim: process.displayName)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(verbatim: "\(process.id)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    if let cpu = process.cpuPercent {
                        Text("\(cpu.formatted(.number.precision(.fractionLength(1)))) %")
                    }
                    if let memory = process.memory {
                        Text(memory, format: .byteCount(style: .memory))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline.monospacedDigit())
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityHint("Shows ways to end it")
    }
}
