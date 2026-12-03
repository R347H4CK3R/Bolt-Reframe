from pathlib import Path
root=Path(__file__).resolve().parents[1]
s=(root/'Sources/BoltPhotoScreen.swift').read_text()
assert 'Make MP4 from this photo' in s, 'The generated photo does not feed an MP4 export'
assert 'Not AI-generated motion' in s
task=s.split('private func makeClip',1)[1].split('private func removeOutput',1)[0]
assert 'result?.cgImage' in task and 'BoltStoryboardMovie.write' in task
assert 'Task.checkCancellation()' in task and 'removeItem(at: file)' in task
assert 'clipTask?.cancel()' in s
print('PASS: AI still feeds the bounded storyboard MP4 writer; cancellation and honest labeling remain explicit.')
