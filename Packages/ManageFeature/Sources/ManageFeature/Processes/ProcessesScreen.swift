import DesignSystem
import SwiftUI

struct ProcessesScreen: View {
    @State private var model: ProcessesModel
    @State private var selected: RemoteProcess.ID?

    init(runner: HostRunner) {
        _model = State(initialValue: ProcessesModel(runner: runner))
    }

    var body: some View {
        content
            .navigationTitle("Processes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort by", selection: $model.order) {
                        ForEach(ProcessOrder.allCases) { Text($0.rawValue) }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if model.all != nil, model.problem == nil {
                    SearchBar("Search processes", text: $model.search)
                }
            }
            .background(.page)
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
            ForEach(model.visible) { process in
                ProcessRow(
                    process: process,
                    order: model.order,
                    canAskToQuit: model.canAskToQuit,
                    isSelected: selected == process.id
                ) {
                    withAnimation(.snappy) { selected = selected == process.id ? nil : process.id }
                } end: { force in
                    model.pending = .init(process: process, force: force)
                }
                .quietListRow()
            }
            if !model.canAskToQuit {
                Text("Windows can't ask a program to quit over SSH, only end it.")
                    .textRole(.caption)
                    .foregroundStyle(.quietText)
                    .padding(.vertical, 12)
                    .quietListRow()
            }
        }
        .quietList()
        .refreshable { await model.refresh() }
        .overlay {
            if model.visible.isEmpty { ContentUnavailableView.search(text: model.search) }
        }
    }
}

/// Tapping a process replaces its number with a button that ends it.
private struct ProcessRow: View {
    let process: RemoteProcess
    let order: ProcessOrder
    let canAskToQuit: Bool
    let isSelected: Bool
    let select: () -> Void
    let end: (_ force: Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: select) {
                HStack(spacing: 12) {
                    Text(verbatim: process.displayName)
                        .foregroundStyle(.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    if !isSelected {
                        Text(verbatim: value).foregroundStyle(.quietText).monospacedDigit()
                    }
                }
                .textRole(.body)
                .frame(minHeight: 66)
                .contentShape(.rect)
            }
            .accessibilityHint("Shows the button that ends it")
            if isSelected {
                Button {
                    end(!canAskToQuit)
                } label: {
                    Text(canAskToQuit ? "Quit" : "End")
                        .textRole(.button)
                        .foregroundStyle(.destructive)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(.quietFill, in: .capsule)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Text(verbatim: "Number \(process.id)")
            if canAskToQuit { Button("Quit", systemImage: "xmark") { end(false) } }
            Button("Force Quit", systemImage: "xmark.octagon", role: .destructive) { end(true) }
        }
    }

    private var value: String {
        if order != .memory, let cpu = process.cpuPercent {
            return "\(cpu.formatted(.number.precision(.fractionLength(cpu < 10 ? 1 : 0)))) %"
        }
        return process.memory?.formatted(.byteCount(style: .memory)) ?? ""
    }
}
