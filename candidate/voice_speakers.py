"""Prepare non-overlapping reference ranges from diarization, without identifying people."""
from collections import Counter, defaultdict

def solo_samples(segments, duration_ms):
    if type(duration_ms) is not int or not 0 < duration_ms <= 21_600_000:
        raise ValueError("Expected a clip duration no greater than six hours.")
    events = defaultdict(Counter)
    result = {}
    for i, (label, start, stop) in enumerate(segments):
        if i >= 200_000:
            raise ValueError("Too many speaker segments.")
        if not isinstance(label,str) or not label.strip() or len(label)>100:
            raise ValueError("Missing or invalid speaker label.")
        if type(start) is not int or type(stop) is not int or not 0 <= start < stop <= duration_ms:
            raise ValueError("Speaker segment lies outside the clip.")
        if label not in result and len(result) >= 256:
            raise ValueError("Too many distinct speaker labels.")
        result.setdefault(label, [])
        events[start][label] += 1
        events[stop][label] -= 1
    previous = 0
    active = Counter()
    for point in sorted(events):
        if previous < point and len(active)==1:
            label = next(iter(active))
            out = result[label]
            if out and out[-1][1]==previous:
                out[-1] = (out[-1][0],point)
            else:
                out.append((previous,point))
        for label, delta in events[point].items():
            active[label] += delta
            if active[label]==0:
                del active[label]
        previous=point
    return result
