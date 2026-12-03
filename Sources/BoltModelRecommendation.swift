import Foundation

/// Pure offline recommendation. The installed inventory is supplied by the trusted app-local
/// loader, not the discovery catalog, model text, or imported metadata. No loading or downloading
/// occurs here. The runtime must verify its current installed inode before using a recommendation.
enum BoltModelRecommendation {
    enum Capability: String, Hashable, Sendable {
        case text, coding, structuredOutput, vision
    }

    struct ArtifactIdentity: Equatable, Sendable {
        let id: String
        let revision: String
        let sha256: String
        let byteCount: Int64

        /// Use for a reviewed expected identity when locking a manual selection.
        init(catalog: BoltModelCatalogPolicy.Entry) {
            self.init(id: catalog.id, revision: catalog.revision,
                      sha256: catalog.sha256, byteCount: catalog.byteCount)
        }

        /// A receipt may contain this identity only after an actual local check measured it.
        init(id: String, revision: String, sha256: String, byteCount: Int64) {
            self.id = id
            self.revision = revision
            self.sha256 = sha256
            self.byteCount = byteCount
        }
    }

    struct Installed: Sendable {
        let catalog: BoltModelCatalogPolicy.Entry
        /// Optional for incomplete inventory; nil can never become a recommendation.
        /// The adapter must provide observed bytes/digest from the installed inode, not echo metadata.
        let receipt: ArtifactIdentity?
        /// Capabilities approved for the exact installed artifact and native runtime by the adapter.
        let capabilities: Set<Capability>
    }

    struct Requirements: Sendable {
        /// Inject a conservative current budget (including thermal/memory safety margins) measured
        /// by the integrating app. There is deliberately no device-specific default.
        let memoryBudgetBytes: Int64
        let contextTokens: Int
        let capabilities: Set<Capability>
    }

    enum AutoProfile: Sendable {
        case memorySaver
        case contextHeadroom
    }

    enum Mode: Sendable {
        /// The caller must record that the user chose Auto. This never authorizes a download.
        case automatic(AutoProfile)
        /// This complete identity, not just the mutable catalog/display ID, is locked.
        case manualLocked(ArtifactIdentity)
    }

    enum Ineligibility: Equatable, Sendable {
        case missingReceipt, receiptMismatch, missingCapabilities, insufficientContext, insufficientMemory
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidRequirements, ambiguousInventory, noEligibleInstalled
        case lockedNotInstalled, lockedIdentityChanged, lockedIneligible(Ineligibility)
    }

    /// Returns only the selected local identity for UI review/use. Do not call again to silently
    /// substitute if a selected model later fails to load; expose that error and require a new choice.
    static func recommend(in inventory: [Installed], mode: Mode, requirements: Requirements)
    -> Result<ArtifactIdentity, Failure> {
        guard requirements.memoryBudgetBytes >= 0, requirements.contextTokens > 0,
              !requirements.capabilities.isEmpty else { return .failure(.invalidRequirements) }
        var ids = Set<String>()
        for model in inventory {
            guard ids.insert(model.catalog.id.lowercased()).inserted else {
                return .failure(.ambiguousInventory)
            }
        }

        switch mode {
        case let .manualLocked(lock):
            guard let model = inventory.first(where: { $0.catalog.id == lock.id }) else {
                return .failure(.lockedNotInstalled)
            }
            guard ArtifactIdentity(catalog: model.catalog) == lock ||
                  reviewedInstalledDerivative(for: model.catalog) == Optional(lock) else {
                return .failure(.lockedIdentityChanged)
            }
            if let why = ineligible(model, requirements) {
                return .failure(.lockedIneligible(why))
            }
            // A valid stock or packed receipt is still not interchangeable under manual lock.
            guard model.receipt == Optional(lock) else { return .failure(.lockedIdentityChanged) }
            return .success(lock)
        case let .automatic(profile):
            let candidates = inventory.filter { ineligible($0, requirements) == nil }
            guard let selected = candidates.min(by: { precedes($0, $1, profile: profile) }),
                  let receipt = selected.receipt else {
                return .failure(.noEligibleInstalled)
            }
            return .success(receipt)
        }
    }

    private static func ineligible(_ model: Installed, _ needs: Requirements) -> Ineligibility? {
        guard let receipt = model.receipt else { return .missingReceipt }
        guard receipt == ArtifactIdentity(catalog: model.catalog)
                || reviewedInstalledDerivative(for: model.catalog) == Optional(receipt) else {
            return .receiptMismatch
        }
        guard needs.capabilities.isSubset(of: model.capabilities) else { return .missingCapabilities }
        guard needs.contextTokens <= model.catalog.contextTokens else { return .insufficientContext }
        guard needs.memoryBudgetBytes >= max(model.catalog.estimatedMemoryBytes, receipt.byteCount) else {
            return .insufficientMemory
        }
        return nil
    }

    private static func reviewedInstalledDerivative(for entry: BoltModelCatalogPolicy.Entry) -> ArtifactIdentity? {
        typealias Reviewed = BoltModelCatalogPolicy.ReviewedQwen3
        guard Reviewed.matchesSource(entry) else { return nil }
        return ArtifactIdentity(id: entry.id, revision: entry.revision,
                                sha256: Reviewed.packedSHA, byteCount: Reviewed.packedBytes)
    }

    private static func precedes(_ lhs: Installed, _ rhs: Installed, profile: AutoProfile) -> Bool {
        let a = lhs.catalog, b = rhs.catalog
        switch profile {
        case .memorySaver:
            if a.estimatedMemoryBytes != b.estimatedMemoryBytes {
                return a.estimatedMemoryBytes < b.estimatedMemoryBytes
            }
            if a.contextTokens != b.contextTokens { return a.contextTokens > b.contextTokens }
        case .contextHeadroom:
            if a.contextTokens != b.contextTokens { return a.contextTokens > b.contextTokens }
            if a.estimatedMemoryBytes != b.estimatedMemoryBytes {
                return a.estimatedMemoryBytes < b.estimatedMemoryBytes
            }
        }
        return a.id < b.id
    }
}
