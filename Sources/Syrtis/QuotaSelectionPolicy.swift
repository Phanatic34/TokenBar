import Foundation
import TokenBarCore

/// Shared quota-selection policy for the tray and Settings preview. Both live
/// and demo callers use the same payload-aware canonical migration.
///
/// `persistedAccount` is the account an explicit selection belongs to, read
/// from `TrayAnimator.quotaAccountKey` beside the selection string: nil for
/// the primary account (every selection persisted before extra accounts could
/// be picked), or an extra account's `accountKey`. Auto mode ignores it.
enum QuotaSelectionPolicy {
    /// How a menu-bar quota choice names its account: "Claude Code" for the
    /// primary, "Claude Code · work" for an extra account. Shared by the
    /// Settings picker and the right-click menu so both name it the same way
    /// the Agent-limits card does.
    static func sourceTitle(_ identity: AccountIdentity) -> String {
        let name = ClientRegistry.style(identity.clientId).displayName
        guard let label = identity.accountLabel else { return name }
        return "\(name) · \(label)"
    }

    static func effectiveSelection(
        payload: AgentUsagePayload?,
        persistedSelection: String,
        persistedAccount: String? = nil,
        excluding: Set<String>
    ) -> String {
        QuotaResolver.canonicalSelection(
            payload: payload, selection: persistedSelection, accountKey: persistedAccount)
    }

    /// Returns a stable card-id selection only when the current payload proves
    /// that a persisted pre-v3 label has one unambiguous migration target.
    static func migrationToPersist(
        payload: AgentUsagePayload?,
        persistedSelection: String,
        persistedAccount: String? = nil
    ) -> String? {
        let canonical = QuotaResolver.canonicalSelection(
            payload: payload, selection: persistedSelection, accountKey: persistedAccount)
        guard canonical != QuotaResolver.auto, canonical != persistedSelection else { return nil }
        return canonical
    }

    static func resolve(
        payload: AgentUsagePayload?,
        persistedSelection: String,
        persistedAccount: String? = nil,
        excluding: Set<String>
    ) -> (clientId: String, accountKey: String?, window: UsageWindow)? {
        let selection = effectiveSelection(
            payload: payload,
            persistedSelection: persistedSelection,
            persistedAccount: persistedAccount,
            excluding: excluding)
        return QuotaResolver.resolve(
            payload: payload, selection: selection, accountKey: persistedAccount,
            excluding: excluding)
    }

    /// One letter naming the selected window's length, drawn in front of the
    /// menu-bar gauge: H (up to 6 hours), D (about a day), W (about a week),
    /// M (about a month). Read from the window's own `durationSeconds`, which
    /// the engine sets from the provider, a fixed contract or confirmed
    /// observation, so no provider's labels are parsed. A window whose length
    /// is not known yet (learning, or a provider that never states one) gets
    /// no letter rather than a guess, and so does any other length.
    static func windowLetter(durationSeconds: Int64?) -> String? {
        guard let s = durationSeconds, s > 0 else { return nil }
        let hour: Int64 = 3600, day = 24 * hour
        switch s {
        case ...(6 * hour): return "H"
        case (20 * hour)...(30 * hour): return "D"
        case (6 * day)...(8 * day): return "W"
        case (27 * day)...(32 * day): return "M"
        default: return nil
        }
    }

    static func resolveWindowLetter(
        payload: AgentUsagePayload?,
        persistedSelection: String,
        persistedAccount: String? = nil,
        excluding: Set<String>
    ) -> String? {
        windowLetter(durationSeconds: resolve(
            payload: payload,
            persistedSelection: persistedSelection,
            persistedAccount: persistedAccount,
            excluding: excluding)?.window.durationSeconds)
    }

    /// A missing outer payload may reuse the last-good scalar. Once a payload
    /// arrives, only a finite value resolved from that payload is valid.
    static func resolveRemainingPercent(
        payload: AgentUsagePayload?,
        persistedSelection: String,
        persistedAccount: String? = nil,
        excluding: Set<String>,
        cachedRemaining: Double?
    ) -> Double? {
        guard payload != nil else { return cachedRemaining }
        guard let remaining = resolve(
            payload: payload,
            persistedSelection: persistedSelection,
            persistedAccount: persistedAccount,
            excluding: excluding)?.window.remainingPercent,
            remaining.isFinite
        else { return nil }
        return remaining
    }

    /// When the selected reading was fetched (#8): the `updatedAt` of the
    /// snapshot `resolve` picked. Rust's same-binding `last_good` fallback
    /// keeps the original fetch's `updated_at`, so an explicit selection served
    /// from it reports its real age. This is only as accurate as the
    /// snapshot's own `updatedAt`; a provider that serves cached data under a
    /// fresh stamp is reported younger than it is.
    static func resolvedAt(
        payload: AgentUsagePayload,
        persistedSelection: String,
        persistedAccount: String? = nil,
        excluding: Set<String>
    ) -> Date? {
        guard let resolved = resolve(
            payload: payload, persistedSelection: persistedSelection,
            persistedAccount: persistedAccount, excluding: excluding),
            let agent = payload.agents.first(where: {
                $0.clientId == resolved.clientId && $0.accountKey == resolved.accountKey
            }),
            let ms = WindowCardLoader.parseISO8601Ms(agent.updatedAt)
        else { return nil }
        return Date(timeIntervalSince1970: Double(ms) / 1000)
    }
}
