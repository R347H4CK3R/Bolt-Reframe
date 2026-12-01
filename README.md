# Bolt • local assistant and learning dashboard

A fresh iPhone app identity, separate from the old Bolt builds and from OneKit's already-delivered project. The assistant keeps Qwen and the existing local utilities on the phone. Its bundled model file is **BoltCore.gguf**, with unchanged pinned weights. Packaging rejects a final IPA of 3 GB or more. The laptop is optional and never required for chat or local tools.

- **Assistant** runs Qwen3 4B with the original local utility engine. Its bundled model is read-only; local workspace files stay in the Bolt sandbox.
- **Learn** imports a verified-format Windows training status JSON through Files. It shows benchmark counts and what changed, with an explicit *candidate only* state. This data is never executed and does not update the model.
- **Toolbox** gives direct access to the existing note/file sandbox and the local tool recipe UI. It is not unrestricted Windows or macOS control.

## Auto and Offline preview
In Assistant, enter a reference question and tap the globe. Auto sends only that question to English Wikipedia and Bolt shows the top returned excerpt immediately, with links. Tap **Summarize sources locally** for a short optional answer from Qwen. Ordinary send stays local except a request like `latest GitHub release owner/repo`. That exact command sends only the public repository name to the GitHub API, reports the stable release directly from the response, and does not guess if unavailable. Auto falls back to a visibly unsourced local answer on network failure or no references. It does not search news or the whole web. Switch to Offline in the Assistant menu or on the Tool recipes screen; in-flight Bolt requests are cancelled. Local tools and Files imports remain available. Reconnecting does not replay requests. No research content is sent to the laptop trainer.

Windows Peer is a pairing preview with two explicitly confirmed actions: open Calculator and open Notepad. It is not screen sharing, remote shell, unrestricted desktop control, or a background job runner. See [Windows Peer setup](WindowsPeer/README.md). Broader search and verified laptop training are still pending.

## Laptop to iPhone
The Windows setup writes `status_latest.json` only after a bounded candidate run finishes. Share that single JSON privately to Files, open **Learn → Import laptop report**, and select the file. It checks the five fixed benchmark IDs and fingerprint, scores, consistency, and file size. This version does not open a network listener, automatically upload your data, or install weights. There is no verified training report to import until the first real laptop run succeeds.

If a candidate improves a held-out check, that is evidence for that case only. A candidate becomes a phone model only through a separate reviewed GGUF export and import. A report is not signed attestation, internet credentials, or a model artifact.

## Build the Bolt 2.0 candidate
Use a Mac with full Xcode selected, the iOS SDK, and XcodeGen. The laptop trainer and any new trained checkpoint are not required.

```sh
python3 Tests/test_build_contract.py
./scripts/test-core.sh
swiftc -swift-version 6 Sources/LearningReport.swift Tests/LearningReportTests.swift -o /tmp/bolt-receipt-check
/tmp/bolt-receipt-check
./scripts/build-ipa.sh --compile-only
./scripts/build-ipa.sh --full
```

Compile-only verifies the unsigned native ARM64 executable and writes `build/native-compile.txt` without downloading the 2.5 GB Qwen file. It does not create an IPA. Full build adds the exact pinned model after compilation and verifies its SHA-256 from inside `build/Bolt-Bundled-unsigned.ipa`. A valid pre-staged stock GGUF can be supplied with `ONEKIT_STOCK_MODEL=/absolute/path/to/file.gguf`. For private GitHub Actions use the manual workflow after checking remaining macOS runner allowance and a no-overage budget; full IPA upload is off by default. A Mac running the full command locally can retain the large IPA without a workflow artifact.

**Verification boundary:** The inherited Evidence folder covers original OneKit tests. This revision passed Linux build-contract and shell checks, not an Xcode compile or iPhone test. No new model weights are needed or substituted; laptop training is independent.

### Memory preview
The Memory tab stores notes on the current device and recalls up to two short relevant notes in local chat. It never sends notes or chat history to public sources or training. You can delete notes by swiping a row, or with Edit. The preview supports 2,500 notes; long notes are rejected, not silently truncated in storage.

Add public GitHub release sources using `owner/repo`. Followed releases show the previously verified tag and the last successful check date. Checks happen in small batches at most daily per successful source; failed checks retry later without erasing the last result. Offline mode blocks checks and cancels active network work. iOS controls background scheduling; opening Bolt checks overdue sources. This refresh does not train or replace the Qwen weights.
