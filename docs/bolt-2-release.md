# Bolt 2.0 release checklist

**Identity:** `com.nickel.boltreframe`, version 2.0.0, build 14. Keep the installed version and its pairing and local data intact; do not publish over it until the candidate passes. One sideloadable IPA for the app, not a collection of feature IPAs.

**Design:** Mercury-dark teal surfaces, aqua accents, a separate amber Offline cue with text and icons, and the assistant workspace as the first screen. Keep the native tab bar, keyboard behavior, Dynamic Type and accessible labels. Organize tools by user goal and keep the Windows PC entry near the top. Verify chat, Toolbox, and settings at regular and large text sizes, with real simulator captures.

**Release checks**
- [ ] Use the existing app as an upgrade, confirm all chat history and the saved Windows pairing survive.
- [ ] Move a full text export to Files and reopen it; verify the transcript content and line breaks. Swipe down to dismiss the keyboard without losing a draft.
- [ ] Use a real iPhone over Tailscale to launch an installed custom shortcut, verify deletion and stale executable rejection with the Windows action manager. Preserve current built-in launches and game guard.
- [ ] Verify an expiring, locally approved pairing flow without exposing the existing long key. A short number is a match cue, not a replacement password.
- [ ] Verify actual clicks and typing in a harmless foreground Windows app, then verify immediate stop on cancel, expiry or focus change. Do not grant unrestricted or elevated control.
- [ ] Run a real supported AI photo model on iPhone, and record image sizes, memory, cancellation and follow-up generation. Keep storyboard MP4 distinct from generative video unless a real video model passes.
- [ ] Verify a consented voice reference and actual exported voice state with a reload and new audible text. Do not equate an audio export or a mock fixture with a reusable model.
- [ ] Confirm the exact ARM64 IPA, unchanged bundle ID, expected model digest, version/build, SideStore path, and install on a physical iPhone. Do not mark incomplete features as shipped or describe a compile artifact as installable.
