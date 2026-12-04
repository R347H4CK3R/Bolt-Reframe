# FLASH — Project Singularity

Target: FLASH 1.0.0, native ARM64 iOS 26+, iPhone 16 Plus. Engineering checkpoint, not a released product.

- G0: Bolt-Reframe source is preserved in a verified source-only recovery bundle, tagged locally. The installed app, live data, release and remote refs were not modified.
- G1: Offline model/runtime comparison cleared evidence review but no phone benchmark exists. A Linux host booted an isolated guest using QEMU TCG, not the iPhone interpreter. App, browser and device benchmarks remain open.
- G2: Original SwiftUI workspace and calculator are connected to a typed broker in source. Linux workspace and six Swift broker tests passed; native iOS compilation and XCTest are pending. Unintegrated inference and physical testing are not represented as working.
- G3–G8: No gate is closed.

Workstreams, source and tests are in this repository. Dependencies must be signed or pinned and approved before distribution. Details: TEST_RESULTS.md, RELEASE_STATUS.md, KNOWN_LIMITATIONS.md.
