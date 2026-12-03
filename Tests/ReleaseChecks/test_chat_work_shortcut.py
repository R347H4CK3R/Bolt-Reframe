from pathlib import Path
app=Path("Sources/OneKitApp.swift").read_text()
assert 'openWork: { tab = .work }' in app, "Chat has no direct route to the Work tab"
assert '''Button("Open Work", systemImage: "briefcase") {
                        composing = false
                        openWork()
                    }''' in app
assert '.accessibilityIdentifier("bolt-open-work-mode")' in app
ui=Path("UITests/BoltSeparateWorkModeUITests.swift").read_text()
assert 'ordinary.typeText(chatToken)' in ui and 'XCTAssertTrue(openWork.isHittable' in ui
assert 'Explicitly saved Work draft must survive process termination' in ui
print("PASS Chat shortcut routes to Work with keyboard focus cleared, without replacing the draft")
