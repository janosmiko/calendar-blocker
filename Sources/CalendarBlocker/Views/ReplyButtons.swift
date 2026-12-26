import SwiftUI

extension Reply {
    var title: String {
        switch self {
        case .accepted: "Accept"
        case .tentative: "Maybe"
        case .declined: "Decline"
        }
    }
}

struct ReplyButtons: View {
    let current: Reply?
    let send: (Reply) -> Void

    var body: some View {
        HStack {
            Text("Reply")
            ForEach(Reply.allCases, id: \.self) { reply in
                Button { send(reply) } label: {
                    if reply == current { Label(reply.title, systemImage: "checkmark") } else { Text(reply.title) }
                }
                .disabled(reply == current)
                .accessibilityAddTraits(reply == current ? .isSelected : [])
            }
        }
        .labelStyle(.titleAndIcon)
        .help("The organizer can see your reply")
    }
}
