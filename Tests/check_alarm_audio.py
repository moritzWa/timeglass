"""Check ScreenCaptureKit levels against AlarmE2E's monotonic event log."""
import csv
import math
import sys

levels = [[float(value) for value in row] for row in csv.reader(open(sys.argv[1])) if row]
events = [(float(row[0]), row[1]) for row in csv.reader(open(sys.argv[2])) if len(row) >= 2]
ring = next(time for time, event in events if event == "RINGING")
dismiss = next(time for time, event in events if event == "DISMISSED" and time > ring)
assert dismiss - ring >= 6, "Need several complete sound loops"
nonzero_buckets = set()
for time, rms, peak, samples in levels:
    if ring <= time < dismiss and peak > 0.001:
        nonzero_buckets.add(int(time - ring))
assert len(nonzero_buckets) >= 6, f"Expected repeated waveform; active second buckets={nonzero_buckets}"
quiet = [peak for time, rms, peak, samples in levels if dismiss + 0.5 <= time <= dismiss + 2.5]
assert len(quiet) >= 20, "Missing audio samples after dismissal"
assert max(quiet) < 0.00001, f"Audio continued after dismissal: peak={max(quiet)}"
assert all(math.isfinite(value) for row in levels for value in row), "Invalid audio levels"
print(f"PASS: real app audio across {len(nonzero_buckets)} alarm seconds; post-dismiss peak {max(quiet):.8f}")
