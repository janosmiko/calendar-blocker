import SwiftUI

struct ProblemsView: View {
    let problems: [String]

    var body: some View {
        if !problems.isEmpty {
            VStack(alignment: .leading) {
                ForEach(problems.prefix(3), id: \.self) { Label($0, systemImage: "exclamationmark.triangle") }
                if problems.count > 3 { Text("\(problems.count - 3) more") }
            }
            .font(.callout)
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
    }
}
