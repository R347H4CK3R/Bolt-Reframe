# Dependency and redistribution inventory

The initial app uses the Apple SDK (SwiftUI, Foundation, native iOS), signing and Xcode as platform exceptions. FlashCore uses Foundation/SwiftPM without external package dependencies. XcodeGen is a development tool pending exact build version pin. No model or guest image is included. Candidate runtime/model/guest reviews do not constitute dependency choices or redistribution permission. Preserve a separate model card, license notices and benchmarks before adding those components. The current new first-party source has no imported Bolt source.

Reviewed test-only XcodeGen release candidate 2.46.0 (MIT) pinned to official xcodegen.zip SHA-256 4d9e34b62172d645eed6457cac13fc222569974098ef4ee9c3368bedf0196806 for the draft compile-only macOS workflow. No source exposure, run, file upload or framework redistribution has occurred.
