import Foundation

struct StateFile: Sendable {
    let url: URL

    static let standard = StateFile(
        url: .applicationSupportDirectory.appending(path: "CalendarBlocker/state.json"))

    /// Throws on a damaged file, because an empty state would lose track of every copy.
    func load() throws -> AppState {
        guard FileManager.default.fileExists(atPath: url.path) else { return AppState() }
        return try JSONDecoder().decode(AppState.self, from: Data(contentsOf: url))
    }

    func save(_ state: AppState) throws {
        let folder = url.deletingLastPathComponent()
        // The file holds event titles, so only the user can read the folder.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(state).write(to: url, options: .atomic)
    }
}
