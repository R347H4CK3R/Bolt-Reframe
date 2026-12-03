"""Source wiring contract; UIKit expiration/lock is validated separately on iPhone."""
from pathlib import Path
import re,sys
root=Path(sys.argv[1])
screen=(root/"Sources/BoltVideoSaveScreen.swift").read_text()
network=(root/"Sources/BoltNetwork.swift").read_text()
assert '@State private var tryFinishingInBackground = false' in screen
assert 'Toggle("Try finishing when switching apps", isOn:$tryFinishingInBackground)' in screen
assert 'if new == .background && transferLease?.isActive != true { cancelRunning() }' in screen
assert 'guard running==nil, network.mode == .auto, scenePhase == .active else { return }' in screen
assert 'UIApplication.shared.beginBackgroundTask(withName:' in screen
assert 'UIApplication.shared.endBackgroundTask(id)' in screen
assert re.search(r'defer\s*\{\s*transferLease\?\.finish\(\); transferLease=nil; running=nil\s*\}',screen)
assert '.onChange(of:network.generation) { _,_ in cancelRunning() }' in screen
assert re.search(r'\.onDisappear \{\s*cancelRunning\(\)',screen)
assert re.search(r'func cancelRunning\(\) \{\s*running\?\.cancel\(\)\s*transferLease\?\.finish\(\)',screen)
assert 'willPerformHTTPRedirection response:' in network and 'completionHandler(nil)' in network
assert 'guard count<=BoltMediaSource.maximumMovieBytes' in network
assert 'FileProtectionType.complete' in network
assert 'verifyLocalVideoTracks(at:file)' in network
assert 'let token=try gate.begin { session.invalidateAndCancel() }' in network
assert 'URLSessionConfiguration.background' not in network+screen
print('PASS opt-in only; foreground start; finite UIKit lease; cancellation, redirect, streaming cap, local file protection and track gates preserved')
