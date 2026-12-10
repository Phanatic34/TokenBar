import Foundation
import TokenBarCore

/// Names the user gives Claude accounts ("Pro", "Team"), shown wherever an
/// account label appears instead of the config folder's name.
///
/// UserDefaults holds one JSON object: the account's `accountKey` (its config
/// folder's absolute path) to its name, with the primary under `primaryKey`.
/// Every label surface reads a name through `AccountIdentity.accountLabel`,
/// which `installLabelResolver` points here, so no view needs its own lookup.
/// A name never changes which folder, Keychain item or quota history an
/// account uses: those stay keyed by the path.
enum ClaudeAccountNames {
    static let storageKey = "tokenbar.claude.accountNames"

    /// The primary account (`~/.claude`) has no `accountKey`; this stands in
    /// for it in the stored object. No config folder can have an empty path.
    static let primaryKey = ""

    static func load(defaults: UserDefaults = .standard) -> [String: String] {
        decode(defaults.string(forKey: storageKey))
    }

    /// The stored value as a dictionary; empty when absent or unreadable.
    static func decode(_ raw: String?) -> [String: String] {
        guard let raw,
              let names = try? JSONDecoder().decode([String: String].self, from: Data(raw.utf8))
        else { return [:] }
        return names
    }

    static func encode(_ names: [String: String]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(names)) ?? Data("{}".utf8)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    /// The name for one account, or nil when it has none. `accountKey` nil is
    /// the primary.
    static func name(for accountKey: String?, defaults: UserDefaults = .standard) -> String? {
        load(defaults: defaults)[accountKey ?? primaryKey]
    }

    /// Sets or clears one account's name. Surrounding whitespace is dropped,
    /// and a name that is empty after that removes the entry, so the account
    /// goes back to its folder-name label.
    static func setName(
        _ name: String, for accountKey: String?, defaults: UserDefaults = .standard
    ) {
        var names = load(defaults: defaults)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = accountKey ?? primaryKey
        if trimmed.isEmpty {
            names.removeValue(forKey: key)
        } else {
            names[key] = trimmed
        }
        defaults.set(encode(names), forKey: storageKey)
    }

    /// Drops names whose folder is no longer in `extraRoots`. The primary's
    /// name is kept. Called when a folder is removed from Settings, so adding
    /// the same folder again later does not bring back a name the user may
    /// have forgotten.
    static func prune(keeping extraRoots: [String], defaults: UserDefaults = .standard) {
        let names = load(defaults: defaults)
        let kept = names.filter { $0.key == primaryKey || extraRoots.contains($0.key) }
        guard kept.count != names.count else { return }
        defaults.set(encode(kept), forKey: storageKey)
    }

    /// Point `AccountIdentity.accountLabel` at the stored names. Called at
    /// launch; the selftest passes its own suite and restores the default.
    static func installLabelResolver(defaults: UserDefaults = .standard) {
        // UserDefaults is documented thread-safe; it is just not marked Sendable.
        nonisolated(unsafe) let defaults = defaults
        AccountIdentity.claudeAccountName = { name(for: $0, defaults: defaults) }
    }
}
