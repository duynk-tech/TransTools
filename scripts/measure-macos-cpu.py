#!/usr/bin/env python3
"""Measure the installed app without reading transcript or application settings.
Usage: python3 scripts/measure-macos-cpu.py LABEL SECONDS OUTPUT_JSON
CPU 100% represents one logical core; RSS is resident memory, not memory footprint.
"""
import hashlib, json, pathlib, platform, subprocess, sys, time
label, duration, output = sys.argv[1], int(sys.argv[2]), pathlib.Path(sys.argv[3])
if duration < 5: raise SystemExit("Use at least five seconds")
binary = pathlib.Path("/Applications/Trans Tools.app/Contents/MacOS/TransTools")
pids = subprocess.check_output(["pgrep", "-f", "^" + str(binary)], text=True).split()
if len(pids) != 1: raise SystemExit("Expected exactly one installed app process")
pid = pids[0]
def read():
    fields = subprocess.check_output(["ps", "-p", pid, "-o", "time=", "-o", "rss="], text=True).split()
    cpu = 0.0
    for value in fields[0].split(":"): cpu = cpu * 60 + float(value)
    return cpu, int(fields[1]) / 1024
initial, _ = read()
old = initial
start = last = time.monotonic()
rows = []
error = None
try:
    while time.monotonic() - start < duration:
        time.sleep(min(5, max(0, duration - (time.monotonic() - start))))
        now = time.monotonic()
        cpu, rss = read()
        rows.append({"elapsedSeconds": round(now-start, 2), "cpuPercentOneCore": round(100*(cpu-old)/(now-last), 2), "residentMB": round(rss, 2)})
        old, last = cpu, now
except (subprocess.CalledProcessError, ValueError, IndexError) as exc:
    error = type(exc).__name__ + ": process unavailable; measurement interrupted"
elapsed = last - start
result = {"label": label, "pid": int(pid), "platform": platform.platform(), "binarySHA256": hashlib.sha256(binary.read_bytes()).hexdigest(), "complete": error is None, "error": error, "durationSeconds": round(elapsed, 2), "cpuAverage": round(100*(old-initial)/elapsed, 2) if elapsed else None, "cpuPeak5Seconds": max((r["cpuPercentOneCore"] for r in rows), default=None), "ramMinMB": min((r["residentMB"] for r in rows), default=None), "ramMaxMB": max((r["residentMB"] for r in rows), default=None), "samples": rows}
output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(json.dumps(result, indent=2))
print(json.dumps({k: v for k, v in result.items() if k != "samples"}))
if error: raise SystemExit(1)
