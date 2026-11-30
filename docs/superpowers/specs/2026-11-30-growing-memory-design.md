# Bolt growing memory and daily refresh

User-entered memories persist separately from public source subscriptions and from Qwen model training. Bolt never sends personal notes, chat history, or local files as part of refresh. Public subscriptions are explicit, begin with stable GitHub release slugs, and only use Bolt's existing HTTPS service. Check roughly daily while online, including a catch-up when the app opens. iOS decides when a scheduled background task runs; Offline disables it. Preserve the previous verified value if a check fails and show the last successful check. Provide a clear view, manual check, and deletion.

Alternatives: automatically mine conversations (too much incidental private data); manually saved personal notes plus source subscriptions (default); paired laptop checks (later, requires pairing to be live). This change does not modify weights or upload training data. Background checks do not invoke a model.
