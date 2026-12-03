from pathlib import Path
r = Path(__file__).resolve().parents[2]
palette_path = r / 'Sources/BoltV4Interface.swift'
assert palette_path.exists(), 'no v4 interface palette or suggestion view yet'
v4 = palette_path.read_text()
app = (r / 'Sources/OneKitApp.swift').read_text()
for color in ('10141C', '1B2330', '69B9FF', 'FFFFFF', 'A0ADBF', '29313E', '16A34A'):
    assert '0x'+color in v4
for name, subtitle in (('Develop', 'Write and debug code'), ('Explore', 'Learn something new'),
                       ('Create', 'Write and analyze'), ('Research', 'Discover information')):
    assert '"'+name+'"' in v4
    assert '"'+subtitle+'"' in v4
assert 'Intelligence without limits.' in v4 and 'Your assistant. Your device. Your data.' in v4
assert 'if state.modelReplyPhase == .working' in app and 'Local intelligence' in app
assert 'BoltV4Welcome { suggestion in' in app
draft = app.split('BoltV4Welcome { suggestion in', 1)[1].split('\n            }', 1)[0]
assert 'state.input = suggestion.draft' in draft and 'composing = true' in draft
assert '.send(' not in draft and 'network.set(' not in draft
assert 'Bolt v4' in app and 'bolt-v4-new-conversation' in app
assert 'bolt-chat-history' in app and 'bolt-temporary-chat' in app
assert 'Ask Bolt anything…' in app and 'bolt-question' in app
assert 'Private by design · Powered by open technology' in app
print('PASS exact v4 identity and real, non-auto-send routes')
