#!/usr/bin/env python3
"""Summarize a local opt-in ASR trace without printing spoken text."""
import argparse
import json
from pathlib import Path


def analyze(path):
    pending = None
    previous_sequence = 0
    gaps = 0
    pairs = 0
    suspects = []
    incomplete = 0
    for line in path.read_text(encoding="utf-8").splitlines():
        entry = json.loads(line)
        sequence, event = entry["sequence"], entry["event"]
        if sequence <= previous_sequence:
            raise ValueError("Sequence reset: use a separate trace file for each app run")
        gaps += max(0, sequence - previous_sequence - 1)
        previous_sequence = sequence
        if event["phase"] == "before":
            if pending is not None:
                incomplete += 1
            pending = (sequence, event)
        elif event["phase"] == "after":
            if pending is None or sequence != pending[0] + 1:
                incomplete += 1
                pending = None
                continue
            before_sequence, before = pending
            pending = None
            pairs += 1
            delta = event["captionCount"] - before["captionCount"]
            cleared = bool(before["committed"]) and not event["committed"]
            if delta > 1 or (cleared and not event["final"]):
                suspects.append({"beforeSequence": before_sequence, "elapsed": before.get("elapsed"),
                                 "captionDelta": delta, "committedCleared": cleared,
                                 "generationChanged": event["generation"] != before["generation"],
                                 "rawCharacters": len(before["raw"]),
                                 "committedCharacters": len(before["committed"])})
    return {"pairedUpdates": pairs, "missingEvents": gaps,
            "unpairedEvents": incomplete + int(pending is not None), "suspects": suspects}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trace", type=Path)
    args = parser.parse_args()
    print(json.dumps(analyze(args.trace), indent=2))
