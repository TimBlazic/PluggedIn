import SwiftUI

/// Explains a failure in place of the content. Trust problems offer no way to try again.
struct ProblemView: View {
    let problem: Problem
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(
                problem.title,
                systemImage: problem.canRetry
                    ? "exclamationmark.triangle" : "lock.trianglebadge.exclamationmark"
            )
        } description: {
            Text(verbatim: problem.message)
        } actions: {
            if problem.canRetry {
                Button("Try Again", action: retry)
            }
        }
    }
}

extension View {
    func alert(_ problem: Binding<Problem?>) -> some View {
        alert(
            problem.wrappedValue?.title ?? "",
            isPresented: Binding(isPresenting: problem),
            presenting: problem.wrappedValue
        ) { _ in
        } message: {
            Text(verbatim: $0.message)
        }
    }
}

extension Binding where Value == Bool {
    /// True while there is a value. Setting it to false clears the value.
    init<Wrapped: Sendable>(isPresenting value: Binding<Wrapped?>) {
        self.init(
            get: { value.wrappedValue != nil },
            set: { if !$0 { value.wrappedValue = nil } }
        )
    }
}
