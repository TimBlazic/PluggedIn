import DesignSystem
import SwiftUI

struct LicensesView: View {
    var body: some View {
        List(Library.all) { library in
            NavigationLink {
                LicenseText(library: library)
            } label: {
                ValueRow(library.name, value: library.license)
            }
            .quietListRow()
        }
        .quietList()
        .navigationTitle("Licenses")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LicenseText: View {
    let library: Library
    @State private var text = ""

    var body: some View {
        ScrollView {
            Text(text)
                .font(.footnote.monospaced())
                .foregroundStyle(.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
        }
        .background(.page)
        .navigationTitle(library.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { text = library.fullText() }
    }
}
