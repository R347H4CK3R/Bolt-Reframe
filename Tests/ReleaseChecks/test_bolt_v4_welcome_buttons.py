from pathlib import Path

root = Path(__file__).resolve().parents[2]
ui = (root / "Sources/BoltV4Interface.swift").read_text()
test = (root / "UITests/BoltV4WelcomeUITests.swift").read_text()
app = (root / "Sources/OneKitApp.swift").read_text()
assert "LazyVGrid" not in ui, "Four welcome cards should be mounted eagerly"
assert "accessibilityElement(children: .combine)" not in ui, "Expose the real Button, not an AX wrapper"
assert 'Button { choose(suggestion) }' in ui
assert '.accessibilityLabel(Text(suggestion.title + ", " + suggestion.detail))' in ui
assert '.accessibilityIdentifier("bolt-v4-suggestion-" + suggestion.id)' in ui
assert '.contentShape(Rectangle())' in ui
assert '.accessibilityIdentifier("bolt-chat-transcript")' in app
assert 'app.scrollViews["bolt-chat-transcript"]' in test and 'transcript.coordinate(withNormalizedOffset:' in test and 'thenDragTo: end' in test
assert 'app.buttons["bolt-v4-suggestion-research"]' in test and 'research.tap()' in test
assert 'XCTAssertEqual(composer.value as? String, draft)' in test
assert 'Selecting a suggestion must not send it' in test and 'bolt-temporary-input' in test
print("PASS: welcome cards retain native Button accessibility and bounded, real route assertions")
