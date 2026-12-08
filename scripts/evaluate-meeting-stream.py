#!/usr/bin/env python3
"""Local-only transcript regression metrics; never sends audio/text to a server.

Compare an exported notebook JSON session with the exact reference transcript
for the audio used in that session. Text itself is excluded from the report.
"""
import argparse
import json
import math
import re
import unicodedata
from pathlib import Path


def tokens(text, unit="word"):
    normalized = unicodedata.normalize("NFKC", text).casefold()
    if unit == "character":
        return [c for c in normalized if c.isalnum()]
    return re.findall(r"\w+", normalized, flags=re.UNICODE)


def errors(reference, recognized):
    if len(reference) * len(recognized) > 4_000_000:
        raise ValueError("Audio quá dài cho một phép đối chiếu. Chia bộ thử thành các đoạn ngắn.")
    # (distance, substitutions, deletions, insertions), linear-memory DP.
    previous = [(i, 0, 0, i) for i in range(len(recognized) + 1)]
    for index, expected in enumerate(reference, 1):
        current = [(index, 0, index, 0)]
        for column, actual in enumerate(recognized, 1):
            if expected == actual:
                current.append(previous[column - 1])
                continue
            diagonal, above, left = previous[column - 1], previous[column], current[-1]
            candidates = [
                (diagonal[0] + 1, diagonal[1] + 1, diagonal[2], diagonal[3]),
                (above[0] + 1, above[1], above[2] + 1, above[3]),
                (left[0] + 1, left[1], left[2], left[3] + 1),
            ]
            current.append(min(candidates, key=lambda value: value[0]))
        previous = current
    distance, substitutions, deletions, insertions = previous[-1]
    return dict(error_rate=distance / len(reference) if reference else None,
                reference_units=len(reference), recognized_units=len(recognized),
                substitutions=substitutions, deletions=deletions, insertions=insertions)


def evaluate(session, reference, unit="word"):
    rows = session.get("captions", [])
    if not rows:
        raise ValueError("Bản ghi không có câu để kiểm tra.")
    if not tokens(reference, unit):
        raise ValueError("Văn bản chuẩn rỗng.")
    transcript = " ".join(row.get("original", "") for row in rows)
    result = errors(tokens(reference, unit), tokens(transcript, unit))
    ids = [row["id"] for row in rows]
    result.update(unit=unit, caption_count=len(rows), duplicate_caption_ids=len(ids) - len(set(ids)),
                  empty_originals=sum(not row.get("original", "").strip() for row in rows),
                  translated_captions=sum(bool(row.get("vietnamese", "").strip()) for row in rows),
                  verified_current_translations=sum(bool(row.get("vietnamese", "").strip())
                      and row.get("translationSource") == row.get("original") for row in rows))
    # Descriptive timing evidence only: equal starts can be legitimate, and
    # must never be used on their own to delete spoken text.
    invalid = missing = equal = backwards = 0
    previous = None
    for row in rows:
        if "start" not in row or "end" not in row:
            missing += 1
            previous = None
            continue
        start, end = row["start"], row["end"]
        if not all(isinstance(value, (int, float)) and not isinstance(value, bool)
                   and math.isfinite(value) for value in (start, end)):
            invalid += 1
            previous = None
            continue
        if start < 0 or end < start:
            invalid += 1
        if previous is not None:
            equal += int(abs(start - previous) < 0.001)
            backwards += int(start < previous - 0.001)
        previous = start
    result.update(invalid_timestamps=invalid, missing_timestamps=missing,
                  adjacent_equal_starts=equal, backwards_starts=backwards)
    return result


def percentile(values, fraction):
    """Nearest-rank percentile, matching CaptionLatencyTracker in the app."""
    if not values:
        return None
    ordered = sorted(values)
    rank = math.ceil(fraction * len(ordered))
    return ordered[min(len(ordered) - 1, max(0, rank - 1))]


def _summary(values):
    return dict(count=len(values), p50=percentile(values, 0.5), p95=percentile(values, 0.95))


def _number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def latency_report(rows):
    """Translation delay (SC-001) and first-partial delay (SC-002) per stream, from the
    optional `latency` field. Rows without it (older notebooks) are skipped."""
    delays, partials = {}, {}
    for row in rows:
        latency = row.get("latency")
        if not isinstance(latency, dict):
            continue
        role = row.get("streamRole") or "single"
        end, shown = latency.get("speechEndAt"), latency.get("translationShownAt")
        if _number(end) and _number(shown):
            delays.setdefault(role, []).append(max(0.0, shown - end))
        start, first = latency.get("speechStartAt"), latency.get("firstPartialShownAt")
        if _number(start) and _number(first):
            partials.setdefault(role, []).append(max(0.0, first - start))
    report = {}
    for role in sorted(set(delays) | set(partials)):
        report[role] = dict(translation_delay=_summary(delays.get(role, [])),
                            first_partial_delay=_summary(partials.get(role, [])))
    return report


def stream_attribution(rows, partner_reference, me_reference, unit="word"):
    """A caption is attributed correctly when its words overlap more with its own
    stream's reference than with the other stream's. Text is not reported."""
    references = {"partner": set(tokens(partner_reference, unit)), "me": set(tokens(me_reference, unit))}
    checked = correct = 0
    for row in rows:
        role = row.get("streamRole")
        words = set(tokens(row.get("original", ""), unit))
        if role not in references or not words:
            continue
        other = "me" if role == "partner" else "partner"
        checked += 1
        own, foreign = len(words & references[role]), len(words & references[other])
        correct += int(own > foreign or (own == foreign and own > 0 and role == "partner"))
    return dict(captions_checked=checked, correctly_attributed=correct,
                accuracy=correct / checked if checked else None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("notebook", type=Path)
    parser.add_argument("reference", type=Path)
    parser.add_argument("--session-id", required=True, help="ID phiên chạy đúng audio thử")
    parser.add_argument("--unit", choices=["word", "character"], default="word")
    parser.add_argument("--reference-me", type=Path,
                        help="Văn bản chuẩn của luồng Tôi (micro) khi phiên có hai luồng")
    args = parser.parse_args()
    sessions = json.loads(args.notebook.read_text(encoding="utf-8"))
    selected = next((s for s in sessions if s["id"].casefold() == args.session_id.casefold()), None)
    if selected is None:
        parser.error("Không tìm thấy phiên thử. Không tự chọn bản ghi cá nhân khác.")
    reference = args.reference.read_text(encoding="utf-8")
    rows = selected.get("captions", [])
    if args.reference_me:
        me_reference = args.reference_me.read_text(encoding="utf-8")
        partner_rows = [row for row in rows if row.get("streamRole", "partner") == "partner"]
        me_rows = [row for row in rows if row.get("streamRole") == "me"]
        result = dict(partner=evaluate(dict(captions=partner_rows), reference, args.unit),
                      me=evaluate(dict(captions=me_rows), me_reference, args.unit),
                      stream_attribution=stream_attribution(rows, reference, me_reference, args.unit))
    else:
        result = evaluate(selected, reference, args.unit)
    result["latency"] = latency_report(rows)
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
