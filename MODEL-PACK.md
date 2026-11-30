# BoltCore.gguf

- **Source quantization:** [Unsloth Qwen3-4B-Instruct-2507 Q4_K_M](https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/blob/1872720/Qwen3-4B-Instruct-2507-Q4_K_M.gguf), based on Qwen, Apache-2.0.
- **Original SHA-256:** `3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597`.
- **Bolt tool-enabled model file:** 2,497,282,720 bytes; SHA-256 `430e67300a501e31fa0a1a7d458d271c119c20ff2f35e92428619b72d2b6f018`.
- **Identical tensor data region:** SHA-256 `6cbd9eb8183f5fef1040fcee44161dfc44ff8d6430a2ce8454d8fe05a95f9e88`.

Only the tool-definition metadata changed. This is one model, not fine-tuning or a weights merge. Model calls, file operations and the virtual CPU are implemented and authorized by OneKit. The model weights do not contain executable tool code. The resource goes into the .app, is checked inside the .ipa, and is selected on first launch if no explicit user import has replaced it.

Run `./scripts/prepare-bundled-model.sh` to fetch the public base and create the pinned packed resource. If you already have the verified stock file, set `ONEKIT_STOCK_MODEL` to its absolute path. The source ZIP doesn't contain the GGUF because it's over the ChatGPT attachment limit.

The complete tool definitions are in `ModelPack/onekit-tools.json`. Unit tests and live fixture output are under `Evidence`. The compatibility suite explicitly requests a named tool in each test and compares the actual execution output. That checks not just the handler but also the model → tool → result path. It doesn't imply perfect selection from arbitrary prose or a verified iPhone execution.

A recipe can compose these tools without expanding model metadata. For example:

```json
{
  "version": 1,
  "name": "Clean and count",
  "steps": [
    {"tool": "normalize_whitespace", "args": {"text": "one    two three"}},
    {"tool": "text_stats", "args": {"text": "$previous"}}
  ]
}
```

Write that as a .json file for offline import, or use the corresponding in-app sample. `$previous` copies the bounded output of the prior step; every tool and argument are revalidated. No new permissions, scripts or code are installed. The optional user-approved HTTPS recipe download is restricted to raw GitHub/Gist sources. Keep recipe content untrusted and inspect it before running.
