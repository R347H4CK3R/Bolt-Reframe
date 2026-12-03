from pathlib import Path
root=Path(__file__).resolve().parents[2]
app=(root/'Sources/OneKitApp.swift').read_text()
assert 'case home, assistant, work, toolbox' in app, 'Work is just a shortcut group, not a mode'
assert '@State private var workDraft = BoltTaskDraft()' in app
assert '@State private var hasLoadedWorkDraft = false' in app
assert 'BoltWorkScreen(draft: $workDraft, didLoad: $hasLoadedWorkDraft' in app
assert '.tag(BoltTab.work)' in app
for marker in ('bolt-work-projects','bolt-work-files','bolt-work-plugins','bolt-question','bolt-temporary-chat'):
    assert marker in app, f'Existing Chat control {marker} was lost'
screen=(root/'Sources/BoltWorkScreen.swift').read_text()
for dst in ('BoltProjectsScreen()', 'DeskScreen()', 'BoltSkillsScreen()'):
    assert dst in screen
assert '.onAppear(perform: load)' in screen and 'Button("Save work draft"' in screen
assert '.prompt(' not in screen and 'LocalModel' not in screen and 'URLSession' not in screen
assert 'BoltWorkDraftStore' in screen
print('PASS separate root-held Work draft, manual local save, three real routes and preexisting ordinary/Temporary controls')
