"""Summarize the frozen action replays, scoring only the prefix to the first event."""
import csv
from collections import Counter
from pathlib import Path
from statistics import mean

HERE = Path(__file__).resolve().parent
RUNS = HERE.parent / 'confirm-v1' / 'crack' / 'runs'


def read(path):
    with path.open() as stream:
        return list(csv.DictReader(stream))


for batch in ("development", "fresh"):
    events = read(HERE / f"events-{batch}.csv")
    assert len(events) == 1600
    print(batch)
    for arm in ("planner", "periodic", "known-c", "ce-mean", "planner-olf-cm"):
        group = [r for r in events if r["label"] in (arm, arm + "-r2")]
        missed = sum(int(r["first_missed_event"]) != 0 for r in group)
        originally = sum(int(r["reported_rupture"]) for r in group)
        first_event = sum(int(r["first_solver_event"]) != 0 for r in group)
        print(arm, len(group), "reported/first-event", originally, first_event,
              "episodes with a missed event", missed, "truncated return",
              round(mean(float(r["truncated_return"]) for r in group), 4))

events = read(HERE / "events-fresh.csv")
deadlines = {(r["label"], r["seed_index"]): int(r["first_solver_event"]) or 81 for r in events}
# Diagnostics record terminal mass removed for an actual nonterminal update.
# For a reported rupture that update was skipped, so use the replayed root prediction.
failure_replay = {(r["arm"], r["seed_index"], r["block"]): r
                  for r in read(HERE / "reported-failure-decisions.csv")}
assert len(failure_replay) == 26
prefix_probs, failed_probs = [], []
for label in ("planner", "planner-r2"):
    for path in sorted(RUNS.glob(f"diagnostics_{label}_*.csv")):
        for r in read(path):
            block = int(r["block"])
            stop = deadlines[label, r["seed_index"]]
            if block > stop:
                continue
            if r["continuing"] == "true":
                prob = float(r["removed_terminal_mass"])
            else:
                prob = float(failure_replay[label, r["seed_index"], r["block"]]["believed_rupture_prob"])
            prefix_probs.append(prob)
            if block == stop:
                failed_probs.append(prob)
print("first-event prefixes:", len(prefix_probs), "sum predicted:", sum(prefix_probs),
      "events:", len(failed_probs), "zero forecasts at event:", failed_probs.count(0.0),
      "largest forecast at event:", max(failed_probs))
print("reference search on reported failure roots:",
      Counter(r["ref_action"] for r in failure_replay.values()))
