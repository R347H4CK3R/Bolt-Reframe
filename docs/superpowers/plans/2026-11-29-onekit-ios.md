# OneKit iPhone vertical slice

Build an original native standalone app, not a fork of Bolt or a hosted Noema configuration. Use one imported Qwen3 Instruct GGUF, one llama.cpp context, fixed 2048-token window and no account, server, network permissions or privileged entitlements. There is no fallback model or automatic PC handoff.

- Implement source-first bounded seven-tool layer with test fixtures; user imports copies of approved text files into the app's sandbox. Never execute generated shell or write to imported source documents. Tool replies are JSON data.
- Native C adapter isolates llama.cpp ABI; use pinned framework and an off-main Swift actor. The same model plans the tool call and summarizes the result. Fixed output, rounds and tool limits. Ignore preempted work on cancellation; release memory on warning after work yields.
- SwiftUI entry point has chat, visible tool trace, model import, sample project, document import, cancel, and explicit errors. No simulator mock or demo responses inside production.
- XcodeGen hosts just one iOS app target. macOS workflow first runs Foundation unit tests and then compiles a generic arm64 iOS release with signing disabled and checks its Payload. No automatic public release. No signed install or device performance claim before verification.
