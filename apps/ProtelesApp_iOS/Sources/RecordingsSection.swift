import MudAppCore
import MudCore
import SwiftUI

/// Settings ▸ Recordings (I10, D-150): whether sessions are recorded, the
/// space they take, and deleting them.
struct RecordingsSection: View {
    let session: SessionController
    @AppStorage(RecordingFiles.key) private var records = false
    @State private var files: [RecordingRetention.File] = []
    @State private var asksToDelete = false

    var body: some View {
        Section {
            Toggle("Record sessions", isOn: $records)
            if !files.isEmpty {
                LabeledContent("Space used", value: size)
                Button("Delete All Recordings…", role: .destructive) { asksToDelete = true }
                    .confirmationDialog(
                        "Delete all recordings?", isPresented: $asksToDelete, titleVisibility: .visible
                    ) {
                        Button("Delete All", role: .destructive, action: deleteAll)
                    } message: {
                        Text("This can't be undone. The one being made now is kept.")
                    }
            }
        } header: {
            Text("Recordings")
        } footer: {
            Text("What the game sends and what you type, including tells, with passwords hidden. "
                + "Useful for finding out what went wrong. Recordings stay on this device unless you "
                + "share them from the Files app. Proteles keeps the newest \(limit). Turning this on "
                + "takes effect when you next connect.")
        }
        .task { files = RecordingFiles.files() }
        // Off means now, not at the next connection.
        .onChange(of: records) { _, records in
            guard !records else { return }
            Task { await session.stopRecording() }
        }
    }

    private var size: String {
        files.reduce(0) { $0 + $1.bytes }.formatted(.byteCount(style: .file))
    }

    private var limit: String {
        guard let retention = RecordingFiles.retention else { return "" }
        return "\(retention.sessions), up to \(retention.bytes.formatted(.byteCount(style: .file)))"
    }

    private func deleteAll() {
        Task {
            await RecordingFiles.deleteAll(except: session.currentRecordingURL)
            files = RecordingFiles.files()
        }
    }
}
