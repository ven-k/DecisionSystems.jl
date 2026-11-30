"""Summarize the paired eight-mover run (Python standard library)."""
from pathlib import Path
import csv
import math
import statistics
import sys

def analyze(path):
    with path.open() as source:
        rows = list(csv.DictReader(source))
    arms = {policy: {} for policy in ("pf-pomcpow-pool", "slow-zone")}
    for row in rows:
        arm = arms[row["policy"]]
        i = int(row["seed_index"])
        assert i not in arm and int(row["seed"]) == 20260809+i
        arm[i] = row
        n = int(row["blocks"])
        assert 1 <= n <= 60 and len(row["actions"]) == n and set(row["actions"]) <= set("fsx")
        assert int(row["reached"])+int(row["collided"]) <= 1
        assert n == 60 or int(row["reached"])+int(row["collided"]) == 1
    planner, rule = arms.values()
    assert set(planner) == set(rule) == set(range(1, 201))
    for i in planner:
        assert all(planner[i][key] == rule[i][key] for key in ("seed", "mp", "sm0", "vc0"))
    print("| Policy | Episodes | Goals | Collisions | Horizon expirations | Mean return | Decisions | Mean seconds/decision | Decisions within 0.5 s |")
    print("|---|---:|---:|---:|---:|---:|---:|---:|---:|")
    for name, arm in arms.items():
        records = list(arm.values())
        goals = sum(int(r["reached"]) for r in records)
        collisions = sum(int(r["collided"]) for r in records)
        total = sum(int(r["blocks"]) for r in records)
        within = 0
        for r in records:
            fraction = int(r["blocks"])*float(r["frac_dec_le_0p5"])
            assert abs(fraction-round(fraction)) < 1e-5
            within += round(fraction)
        elapsed = sum(int(r["blocks"])*float(r["dec_mean_s"]) for r in records)
        mean_return = statistics.mean(float(r["ret"]) for r in records)
        latency = "<0.001" if elapsed/total < 0.001 else f"{elapsed/total:.6f}"
        print(f"| {name} | {len(records)} | {goals} | {collisions} | {len(records)-goals-collisions} | {mean_return:.2f} | {total} | {latency} | {within}/{total} ({100*within/total:.2f}%) |")
    diff = [float(planner[i]["ret"])-float(rule[i]["ret"]) for i in planner]
    gap = statistics.mean(diff)
    half = 1.971956544249*statistics.stdev(diff)/math.sqrt(len(diff))
    print(f"\nPaired discounted return difference, planner minus rule: {gap:+.2f} (95% paired t interval {gap-half:+.2f} to {gap+half:+.2f}).")
    for key in ("n_fallback","n_filter_error","n_depleted"):
        print(f"{key}: {sum(int(r[key]) for r in planner.values())} across {sum(int(r[key])>0 for r in planner.values())} planner episodes.")
if __name__ == "__main__":
    analyze(Path(sys.argv[1]))
