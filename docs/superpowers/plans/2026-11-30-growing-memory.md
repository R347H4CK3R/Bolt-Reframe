# Bolt growing memory implementation plan

> Execute in order and verify before releasing.

Goal: persistent user-controlled memory and dated public source checks.
Spec: ../specs/2026-11-30-growing-memory-design.md.
Architecture: Foundation persistence and daily eligibility, SwiftUI shared state, existing BoltNetwork only.
Constraints: no extra entitlements, no model change, no private network payload, no redirects, no refresh when Offline.

- [ ] Verify private notes survive a reload, are removable, and cannot become a refresh target.
- [ ] Verify public source aliases deduplicate, due order is oldest first, failures preserve the prior, and successful updates distinguish changed from checked.
- [ ] Run Swift core contract checks, then iOS compile.
- [ ] Wire Memory into the app and prove offline refusal, persisted display, and live sync through the user-facing screens.
- [ ] Verify foreground catch-up and background schedule declaration; leave actual phone timing unclaimed until measured.
