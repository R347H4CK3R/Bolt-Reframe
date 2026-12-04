# Architecture: modular monolith

The iPhone app owns the workspace and renders deterministic state. FlashCore is a separate Swift package with no third-party package dependencies. A typed broker, not a model, authorizes tools. The package includes a checked arithmetic adapter, scoped grants and a bounded atomic journal. The first-party app may create a grant only after a trusted user action for the exact request. A grant is not serializable and cannot travel from a model, webpage, imported chat or plugin. No arbitrary execution exists.

Planned boundaries: local inference emits bounded text and typed proposals; memory is encrypted using an independently verified device storage layer; guest runtime is an optional isolated component with only explicitly scoped display/input/files/network adapters. Default no network or remote compute. Code, assets, weights and build tools have independent license receipts. No dependency is selected for release by popularity or host-only evidence.
