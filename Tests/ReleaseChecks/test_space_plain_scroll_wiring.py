from pathlib import Path
import sys
s=Path(sys.argv[1]).read_text()
body=s[s.index('struct BoltSpaceScreen: View'):s.index('private struct BoltSpacePreview: View')]
assert '        List {' not in body, 'grid lives inside a UIKit List row'
assert '        ScrollView {' in body and 'LazyVGrid' in body
view=body[body.index('private func previewLink'):body.index('private func load')]
assert view.index('.contentShape(Rectangle())') < view.index('.buttonStyle(.borderless)')
assert 'selectedPreview = entry' in view
print('PASS plain scroll grid, entire rendered card inside single button hit region.')
