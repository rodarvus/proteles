import Foundation
@testable import MudCore
import Testing

/// Closing the mapper's store releases its files (I7, D-140): an import
/// replaces them only after this.
@Suite("MapperStore.close")
struct MapperStoreCloseTests {
    @Test(
        "After close, the database and its sidecars can be removed and the store fails like a closed database"
    )
    func close() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("close-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Aardwolf.db")
        let store = try MapperStore(url: url)
        _ = try store.loadGraph()
        store.close()
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: url.path + suffix)
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(throws: (any Error).self) { try store.loadGraph() }
    }
}
