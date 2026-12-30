"""Recompute the three experiment tables. Python 3.9+ and Node 24.24.0."""
import csv
import json
import subprocess
from pathlib import Path
from statistics import fmean

ROOT = Path(__file__).resolve().parent
POLICIES = ("fcfs", "edf", "pcads")
RUNS = (
    ("replay", 108, ["paired.mjs"]),
    ("explore", 180, ["validate.mjs"]),
    ("holdout", 60, ["validate.mjs", "--holdout"]),
)


def index(rows):
    result = {}
    scenarios = {}
    for row in rows:
        group, seed, policy = (row[k] for k in ("group", "seed", "algorithm"))
        key = group, seed, policy
        if key in result or policy not in POLICIES:
            raise ValueError(f"Duplicate or unknown policy at {key}")
        digest = row["hash"]
        if not digest or scenarios.setdefault((group, seed), digest) != digest:
            raise ValueError(f"Unpaired workloads at {key}")
        result[key] = row
    if not scenarios or len(result) != len(POLICIES) * len(scenarios):
        raise ValueError("Incomplete policy comparison")
    return result


def compare(expected, actual):
    saved = index(expected)
    fresh = index([{k: "" if v is None else str(v) for k, v in row.items()}
                   for row in actual])
    if saved.keys() != fresh.keys():
        raise ValueError(f"Different runs: {saved.keys() ^ fresh.keys()}")
    for key, row in saved.items():
        if row != fresh[key]:
            fields = sorted(k for k in row.keys() | fresh[key].keys()
                            if k not in row or k not in fresh[key] or row[k] != fresh[key][k])
            raise ValueError(f"{key} differs in {fields}")
    return fresh


def report(rows):
    seeds = json.loads((ROOT / "design.json").read_text())["holdoutSeeds"]
    if {("holdout", str(s), p) for s in seeds for p in POLICIES} != rows.keys():
        raise ValueError("Holdout differs from design.json")

    def values(policy, field):
        return [float(rows["holdout", str(s), policy][field]) for s in seeds]

    for field in ("objective", "misses", "bill", "completed"):
        means = [fmean(values(p, field)) for p in POLICIES]
        print(f"{field:10} FCFS {means[0]:.6f} EDF {means[1]:.6f} PCADS {means[2]:.6f}")
    pairs = list(zip(values("pcads", "objective"), values("edf", "objective")))
    print("PCADS vs EDF objective (lower wins):",
          sum(a < b for a, b in pairs), "wins,",
          sum(a == b for a, b in pairs), "ties,",
          sum(a > b for a, b in pairs), "losses")


if __name__ == "__main__":
    for name, count, args in RUNS:
        result = subprocess.run(["node", "--permission", "--allow-fs-read=.", *args],
                                cwd=ROOT, stdout=subprocess.PIPE, check=True)
        with (ROOT / "evidence" / f"{name}.csv").open(newline="") as file:
            verified = compare(csv.DictReader(file), json.loads(result.stdout)["data"])
        if len(verified) != count:
            raise ValueError(f"{name}: expected {count} rows")
        print(f"{name}: {count} rows matched")
        if name == "holdout":
            report(verified)
