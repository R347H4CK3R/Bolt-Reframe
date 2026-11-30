# Bolt Studio: native photo model acceptance

First benchmark candidate: Apple Core ML Stable Diffusion 2 base, compiled 6-bit Split Einsum V2, 512 × 512. This is an AI image generation candidate, not an illustration preset or a capability already shipped.

- Model card: https://huggingface.co/apple/coreml-stable-diffusion-2-base-palettized
- Exact file and checksum: https://huggingface.co/apple/coreml-stable-diffusion-2-base-palettized/blob/main/coreml-stable-diffusion-2-base-palettized_split_einsum_v2_compiled.zip
- SHA-256: 5545cdf6ce5522492e8e8ccd728ab99a55791d27354b33245d4c07e764eaf482
- Upstream archive listing: about 1.14 GB; not an IPA payload yet.
- Runtime: https://github.com/apple-aiml-research/ml-stable-diffusion ; StableDiffusion product. A runtime and weights are separate license surfaces. Review both license files, notices and model license/use restrictions before any distribution.

Acceptance before offering Generate: verify the digest and exact file hierarchy; load one approved local model only, release Qwen memory before generation, use CPU and Neural Engine with reduceMemory, run 512 × 512 sequentially. On physical iPhone 16 Plus, save dimensions, three prompt/seed sets, time, peak process memory, thermal state, cancel behavior, and separately verify a second request after unlocking/reopening. Record simulator/native build separately. Compare 6-bit to native 16-bit at matched steps for quality/time/memory, not an unsupported percentage claim. Do not report successful inference from loading a model or showing an image generated elsewhere.

Keep current offline illustration and MP4 storyboard working without any model pack. No automatic download, no billing, no bundled weights before the distribution, package, and physical device gates. AI video and multi-speaker voice exports remain independent.
