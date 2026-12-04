# Evidence snapshot

2026-12-04: Bolt backup restored into a clean Git repo, verified refs and fsck. FLASH detached source restore checked exact SHA values. Source-only workspace wiring fixture passed. Independent Linux host boot: QEMU standard TCG, 1 vCPU, 256 MiB, Debian kernel plus BusyBox, loopback-only; PID 1 marker and shutdown. Not interpreted TCI or iPhone. No iOS/IPA/physical pass.

Swift 6.4.3 Linux x86_64: Foundation-only workspace fixture passed save, edit, completion, validation and corrupt-store preservation. Six FlashCore tests ran and passed: exact authorization, checked arithmetic, reopen/dedup, interruption without replay, corrupt/symlink journal refusal, and ID capacity. Test-only name collision with Foundation.Operation was fixed without weakening assertions. SwiftUI/XCTest sources passed Swift syntax parsing only. They have not type-checked against the Apple SDK or run in Simulator.

Separate host inference feasibility, llama.cpp b12847 x86_64 CPU with 2 threads, official SmolLM2-360M-Instruct Q8 verification by pinned SHA-256. Real output was "2 + 2 = 4" when instructed to emit only the number: format FAIL. With a numeric grammar, it emitted "2": answer FAIL. Both generated real tokens. The tests do not establish model suitability, semantic correctness, iPhone speed, first visible token, or app inference. Keep the deterministic arithmetic adapter.
