"""Prints a Markdown table of what was typed, expected and read back. It never changes an expected text or hides a miss."""
import csv
import os
import re
import statistics
import sys

out, name, how = sys.argv[1:4]


def table(path):
    if not os.path.exists(path):
        return {}
    with open(path, encoding="utf-8") as f:
        return {r["id"]: r for r in csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE)}


with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "rows.tsv"), encoding="utf-8") as f:
    rows = list(csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE))
runs = [{**table(f"{out}/plain-{n}.tsv"), **table(f"{out}/switched-{n}.tsv")} for n in (1, 2)]
print(f"## {name}\n\nFeasibility trial with made-up rows, not a score. Enabled by: {how}.\n")
print("| id | kind | keys | expected | run 1 | run 2 | same twice | as expected | ms 1 | ms 2 | source |")
print("|---|---|---|---|---|---|---|---|---|---|---|")
times = []
for r in rows:
    a, b = (run.get(r["id"]) for run in runs)
    text = [x["output"] if x else "(no row)" for x in (a, b)]
    want = r["expected"]
    match = "yes" if text[0] == want else "except spaces" if text[0].replace(" ", "") == want else "no"
    times += [int(x["ms"]) for x in (a, b) if x]
    left = " (left uncommitted)" if a and a["still_marked"] == "1" else ""
    print(f"| {r['id']} | {r['kind']} | `{r['keys']}` | {want} | {text[0]}{left} | {text[1]} | {'yes' if a and b and text[0] == text[1] else 'no'} "
          f"| {match} | {a['ms'] if a else '-'} | {b['ms'] if b else '-'} | {a['source'] if a else '-'} |")
if times:
    print(f"\n{len(times)} rows typed, median {statistics.median(times):.0f} ms, mean {statistics.mean(times):.0f} ms, max {max(times)} ms.")
log = f"{out}/taipo-log.txt"
if os.path.exists(log):
    lines = open(log, encoding="utf-8").read()
    for label, pattern in (("after a pause", r"inserted .*? helper ([\d.]+) ms round trip ([\d.]+) ms"),
                           ("before a commit", r"commit-wait \(.*? helper ([\d.]+) ms round trip ([\d.]+) ms")):
        found = [(float(x), float(y)) for x, y in re.findall(pattern, lines)]
        if found:
            helper, trip = zip(*found)
            print(f"\nTaipo model, {label}: {len(found)} answers, model median {statistics.median(helper):.1f} ms, max {max(helper):.1f} ms, "
                  f"round trip median {statistics.median(trip):.1f} ms, max {max(trip):.1f} ms, over 100 ms: {sum(h > 100 for h in helper)}.")
    print(f"\nTaipo gave up waiting for the model (200 ms): {lines.count('timed out')} times.")
