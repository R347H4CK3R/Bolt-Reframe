from pathlib import Path
import sys
s=Path(sys.argv[1]).read_text()
assert 'import ImagePlayground' in s
assert 'if #available(iOS 18.1, *)' in s
assert '@available(iOS 18.1, *)\n@MainActor\nprivate struct BoltSystemPhotoSection' in s
assert '@Environment(\\.supportsImagePlayground)' not in s.split('private struct BoltSystemPhotoSection',1)[0]
assert 'supportsImagePlayground && mode == .auto' in s
assert '.imagePlaygroundSheet(isPresented: $presenting' in s
assert 'guard systemPhotoRequest != nil, network.mode == .auto' in s
assert 'sourceImage: nil' in s
assert 'maxSystemImageBytes' in s and 'kCGImageSourceThumbnailMaxPixelSize' in s
assert 'Photo Library' not in s and 'externalProvider' not in s
print('PASS explicit Apple system image entry, Offline/cap gates, no context or automatic service selection.')
