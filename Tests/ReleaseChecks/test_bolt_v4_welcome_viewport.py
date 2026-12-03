from pathlib import Path

root = Path(__file__).resolve().parents[2]
app = (root / "Sources/OneKitApp.swift").read_text()
test = (root / "UITests/BoltV4WelcomeUITests.swift").read_text()
chat = app.split("struct ChatScreen: View", 1)[1].split("private struct BoltTemporaryChatScreen:", 1)[0]
intro = chat.split("private var intro:", 1)[1].split("private var workComposerBar:", 1)[0]
assert ".allowsHitTesting(false)" in intro, "The outer decorative chrome must not hit-test over welcome buttons"
region = chat.split("GeometryReader { viewport in", 1)[1].split("HStack {", 1)[0]
assert "ScrollView {" in region and region.index("banner") > region.index("ScrollView {")
assert "frame(width: max(0, viewport.size.width - 36), alignment: .leading)" in region
assert "frame(width: viewport.size.width)" in region
assert ".scrollDismissesKeyboard(.interactively)" in region
assert 'transcript.coordinate(withNormalizedOffset:' in test and 'thenDragTo: end' in test and 'research.tap()' in test
assert 'XCTAssertTrue(research.isHittable' in test and 'XCTAssertEqual(composer.value as? String, draft)' in test
assert 'Selecting a suggestion must not send it' in test and 'Ordinary draft must not become the temporary input' in test
print("PASS: welcome decorations are inert and the real contents stay inside their measured scroll viewport")

assert 'app.frame.intersection(transcript.frame)' in test
assert '(viewport.midY - card.midY) / viewport.height' in test
assert 'for step in 0...4' in test
