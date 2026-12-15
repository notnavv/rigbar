import Foundation

struct Profile<Value: Codable & Equatable>: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var value: Value
}

/// A named list of saved settings with one selected entry, stored in UserDefaults.
/// Edits to the live settings are written into the selected profile.
@MainActor
final class ProfileList<Value: Codable & Equatable>: ObservableObject {
    @Published private(set) var profiles: [Profile<Value>]
    @Published private(set) var selectedID: UUID
    private let key: String

    init(key: String, initial: Value) {
        self.key = key
        if let d = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(Stored.self, from: d), !saved.profiles.isEmpty {
            profiles = saved.profiles
            selectedID = saved.profiles.contains { $0.id == saved.selected } ? saved.selected : saved.profiles[0].id
        } else {
            let first = Profile(name: "Profile 1", value: initial)
            profiles = [first, Profile(name: "Profile 2", value: initial), Profile(name: "Profile 3", value: initial)]
            selectedID = first.id
        }
    }

    private struct Stored: Codable { var profiles: [Profile<Value>]; var selected: UUID }

    private func save() {
        if let d = try? JSONEncoder().encode(Stored(profiles: profiles, selected: selectedID)) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }

    var selected: Profile<Value> { profiles.first { $0.id == selectedID } ?? profiles[0] }

    func select(_ id: UUID) { guard profiles.contains(where: { $0.id == id }) else { return }; selectedID = id; save() }

    func updateSelected(_ v: Value) {
        guard let i = profiles.firstIndex(where: { $0.id == selectedID }), profiles[i].value != v else { return }
        profiles[i].value = v
        save()
    }

    @discardableResult
    func add(from v: Value) -> UUID {
        let p = Profile(name: "Profile \(profiles.count + 1)", value: v)
        profiles.append(p)
        selectedID = p.id
        save()
        return p.id
    }

    func duplicate(_ id: UUID) {
        guard let p = profiles.first(where: { $0.id == id }) else { return }
        let copy = Profile(name: "\(p.name) copy", value: p.value)
        profiles.insert(copy, at: (profiles.firstIndex { $0.id == id } ?? profiles.count - 1) + 1)
        selectedID = copy.id
        save()
    }

    func rename(_ id: UUID, to name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[i].name = n
        save()
    }

    func delete(_ id: UUID) {
        guard profiles.count > 1, let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles.remove(at: i)
        if selectedID == id { selectedID = profiles[max(0, i - 1)].id }
        save()
    }
}
