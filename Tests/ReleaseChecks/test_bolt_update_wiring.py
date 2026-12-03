from pathlib import Path
root=Path(__file__).resolve().parents[2]
network=(root/'Sources/BoltNetwork.swift').read_text()
assert 'func checkForBoltUpdate(' in network, 'There is no explicit in-app check on the current source'
start=network.index('func checkForBoltUpdate(')
method=network[start:network.index('\n    }',start)]
assert 'guard mode == .auto' in method and 'guard installed.canCheck' in method
assert 'URLRequest(url: endpoint)' in method and 'let endpoint = BoltUpdateCatalog.catalogURL' in method
assert 'requiredFinalURL: endpoint' in method and 'maxBytes: BoltUpdateCatalog.maximumBytes' in method
assert 'completionHandler(nil)' in network and 'try gate.begin { session.invalidateAndCancel() }' in network
view=(root/'Sources/BoltUpdateScreen.swift').read_text()
assert 'Button("Check catalog"' in view and '.task' not in view
assert '.onChange(of: network.generation)' in view and '.onDisappear' in view
assert 'UIApplication' not in view and 'downloadURL' not in view
print('PASS exact foreground endpoint, hard Offline/redirect/cancel gate, and no auto download or install wiring')
