# Bolt Image Studio: prompt to storyboard
Keep the successful 768×768 PNG/SVG generation and improve the workflow independently of the current candidate. Add a framed stage, prompt starters, repeatable remix, and a timeline with up to six saved shots. The timeline is a sequence of locally generated stills, not a diffusion or video model. Users set duration, reorder and delete scenes, play the timed preview, and share a labeled PNG contact sheet. No media or prompt leaves Bolt until the user explicitly shares.
1. Build a Codable timeline value with bounded durations, stable identity, normalized prompts, replace-on-edit semantics and deterministic ordering.
2. Test add, full limit, moves, deletion, JSON round-trip and total length.
3. Integrate as a separate SwiftUI sheet, with controls in existing studio. Add simulator test for adding two shots from the visible studio, then verifying the timeline and PNG export. Keep candidate unrelated jobs and previously installed IPA unchanged.
