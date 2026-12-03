from pathlib import Path
root=Path(__file__).resolve().parents[2]
catalog=(root/'Sources/BoltV3Catalog.swift').read_text()
app=(root/'Sources/OneKitApp.swift').read_text()
assert 'id: "projects", title: "Projects"' in catalog and 'route: .projects' in catalog, 'Projects still maps to one unsaved starter'
assert 'case .projects: BoltProjectsScreen()' in app
assert 'BoltProjectsScreen(navigationTitle: "Project brief")' in app, 'Work must retain its navigation title contract'
screen=(root/'Sources/BoltProjectsScreen.swift').read_text()
assert 'projects.create(title:' in screen and 'projects.read(id)' in screen and 'projects.save(draft)' in screen
assert '.fileImporter(' in screen and 'startAccessingSecurityScopedResource()' in screen
assert '.quickLookPreview($preview)' in screen
assert 'LocalModel' not in screen and 'URLSession' not in screen and 'Temporary Chat' not in screen
print('PASS separate persisted Projects routing, explicit writes and scoped local file import')
