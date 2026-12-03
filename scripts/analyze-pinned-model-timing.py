#!/usr/bin/env python3
"""Print only fixed timing stages from one synthetic Simulator acceptance attempt."""
import json
import re
import sys
from pathlib import Path

WAIT_BUDGET_MS = 110_000
STAGES = ("coldLoadBegin", "coldLoadEnd", "reusedModel", "prefillBegin", "prefillEnd",
          "firstPiece", "decodeEnd", "answerEnd", "cancellationObserved")
TURN = re.compile(
    r"inference turn=([A-F0-9]{8}-[A-F0-9]{4}-[A-F0-9]{4}-[A-F0-9]{4}-[A-F0-9]{12})"
    r" stage=(" + "|".join(STAGES) + r") elapsed_ms=([0-9]{1,10}) monotonic_ms=([0-9]{1,15})"
)
QA = re.compile(r"qa stage=(firstSendStart|firstWaitStart) monotonic_ms=([0-9]{1,15})")


def summarize(data):
    markers = {}
    turns = []
    for row in data:
        if not isinstance(row, dict):
            continue
        message = row.get("eventMessage")
        if not isinstance(message, str):
            continue
        m = QA.fullmatch(message)
        if m:
            markers.setdefault(m[1], set()).add(int(m[2]))
        else:
            m = TURN.fullmatch(message)
            if m:
                turns.append((int(m[4]), m[1], m[2], int(m[3])))

    if any(len(markers.get(k, ())) != 1 for k in ("firstSendStart", "firstWaitStart")):
        return ["inference_timing=missing_or_ambiguous_test_markers"], 1
    send = next(iter(markers["firstSendStart"]))
    wait = next(iter(markers["firstWaitStart"]))
    if not 0 <= wait - send <= 110_000:
        return ["inference_timing=monotonic_origins_not_comparable"], 1
    deadline = wait + WAIT_BUDGET_MS
    eligible = sorted(t for t in turns if t[0] >= send)
    first = next((t for t in eligible if t[2] in ("coldLoadBegin", "reusedModel")), None)
    if first is None:
        return ["inference_timing=no_first_turn_observed"], 1
    # XCTest and app are both in the same Simulator kernel. Require a plausible
    # first turn relative to the UI action instead of treating cross-clock values as proof.
    if first[0] > deadline or first[0] - send > WAIT_BUDGET_MS:
        return ["inference_timing=first_turn_outside_comparable_window"], 1
    cold = first[2] == "coldLoadBegin"
    stages = [t for t in eligible if t[1] == first[1]]
    lines = [
        f"inference_timing=first_turn_observed cold={str(cold).lower()} wait_budget_ms={WAIT_BUDGET_MS}",
        f"completed_answer_turns={len({t[1] for t in eligible if t[2] == 'answerEnd'})}",
    ]
    for mono, _, stage, elapsed in stages:
        lines.append(f"qa_stage={stage} elapsed_ms={elapsed} offset_from_wait_ms={mono - wait}\n".rstrip())
    for stage in ("prefillBegin", "prefillEnd", "firstPiece", "answerEnd"):
        observed = next((t for t in stages if t[2] == stage), None)
        state = ("unobserved" if observed is None else
                 "yes" if observed[0] <= deadline else "no")
        lines.append(f"{stage}_before_nominal_xctest_deadline={state}")
    # A successful test with unusable/partial telemetry is not a successful diagnostic.
    complete = all(any(t[2] == s for t in stages) for s in ("prefillEnd", "firstPiece", "answerEnd"))
    return lines, 0 if complete else 1


def main(path):
    try:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
        if not isinstance(data, list):
            raise ValueError
        lines, code = summarize(data)
    except (OSError, UnicodeError, ValueError):
        lines, code = ["inference_timing=unreadable_structured_log"], 1
    print("\n".join(lines))
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
