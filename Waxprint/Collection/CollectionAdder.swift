import Foundation
import Observation

/// Adds one release to Nick's collection and fills in its fields (ADR 6):
/// checks for copies he already has, adds one copy, then sets each field.
/// Saving again retries only what failed and never adds a second copy.
/// AppModel keeps one per release, so this holds across leaving the screen.
@Observable
final class CollectionAdder {
    let releaseID: Int
    private let client: DiscogsClient
    private let username: String

    /// Field ID → value Nick entered; empty means not set.
    var values: [Int: String] = [:]
    /// Copies already in the collection, for the duplicate warning.
    private(set) var existing: [CollectionInstance]?
    /// The duplicate check finished, whether or not it succeeded.
    private(set) var checked = false
    private(set) var instanceID: Int?
    /// The folder the added copy is in.
    private(set) var folderID: Int?
    private(set) var savedFields: Set<Int> = []
    /// Field ID → error, for fields whose value didn't save.
    private(set) var failedFields: [Int: String] = [:]
    private(set) var addError: String?
    private(set) var saving = false
    /// An add request went out, so it may have reached Discogs even if it failed.
    private(set) var addAttempted = false
    /// Copy IDs there just before the first add. Only set once, so a late
    /// duplicate check can't make a lost add look like an old copy.
    private var beforeAdd: Set<Int>?

    init(client: DiscogsClient, username: String, releaseID: Int) {
        self.client = client
        self.username = username
        self.releaseID = releaseID
    }

    /// Values entered but not saved yet.
    var unsaved: [Int: String] { values.filter { !$0.value.isEmpty && !savedFields.contains($0.key) } }

    var isDone: Bool { instanceID != nil && addError == nil && failedFields.isEmpty && unsaved.isEmpty }

    func checkExisting() async {
        guard !checked else { return }
        let found = try? await client.instances(user: username, releaseID: releaseID)
        if existing == nil { existing = found }
        checked = true
    }

    /// Adds the copy if it isn't added yet, then sets every value that hasn't
    /// saved yet. A value cleared after failing is no longer retried.
    func save(folderID: Int) async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        addError = nil

        if instanceID == nil {
            do {
                let copy = try await addOnce(folderID: folderID)
                instanceID = copy.id
                self.folderID = copy.folderID
            } catch {
                addError = error.localizedDescription
                return
            }
        }
        guard let instanceID, let folder = self.folderID else { return }
        for (fieldID, value) in values.sorted(by: { $0.key < $1.key }) where !savedFields.contains(fieldID) {
            if value.isEmpty {
                failedFields[fieldID] = nil
                continue
            }
            do {
                try await client.setField(user: username, folderID: folder, releaseID: releaseID,
                                          instanceID: instanceID, fieldID: fieldID, value: value)
                savedFields.insert(fieldID)
                failedFields[fieldID] = nil
            } catch {
                failedFields[fieldID] = error.localizedDescription
            }
        }
    }

    /// When an earlier add failed, it may still have reached Discogs: a copy
    /// that wasn't there before it is that add, in whatever folder it went to.
    private func addOnce(folderID: Int) async throws -> CollectionInstance {
        let now = try await client.instances(user: username, releaseID: releaseID)
        if let before = beforeAdd {
            if let added = now.first(where: { !before.contains($0.id) }) { return added }
        } else {
            beforeAdd = Set(now.map(\.id))
            if existing == nil { existing = now }
        }
        addAttempted = true
        let id = try await client.add(user: username, folderID: folderID, releaseID: releaseID)
        return CollectionInstance(id: id, folderID: folderID)
    }
}
