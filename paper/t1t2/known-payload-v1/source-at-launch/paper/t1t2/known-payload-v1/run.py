"""Launch the first 50 episodes, then the remaining eleven paired-suite chunks."""
import argparse
import csv
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUT = Path(os.environ.get("D5A_OUT", HERE)).resolve()
WARE = ROOT / "WareHouse/warehouse_robots"
ARCH = HERE.parent / "corrected-v1/warehouse"
sys.path.insert(0, str(HERE.parent))
from hostguard import Guard, mem_available_gb, popen

JULIA = os.environ.get("JULIA_BIN", "julia")
SALTS = {"": "0", "-r2": "11400714819323198485", "-r3": "13787848793156543929"}
JOBS = [("known-payload" + suffix, salt, first, first + 49)
        for suffix, salt in SALTS.items() for first in range(1, 201, 50)]
SETTINGS = {"JULIA_NUM_THREADS": "1", "OPENBLAS_NUM_THREADS": "1", "OMP_NUM_THREADS": "1",
            "JULIA_NUM_PRECOMPILE_TASKS": "1", "K_MOVERS": "1", "POLICY": "known-payload"}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_json(path, data):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2) + "\n")
    tmp.replace(path)


def archive_inputs():
    inputs = [ARCH / "manifest.json"]
    for label, salt, first, last in JOBS:
        tag = f'{label.replace("known-payload", "planner")}_{first}-{last}'
        log = ARCH / "runs/logs" / (tag + ".json")
        rec = json.loads(log.read_text())
        assert rec["salt"] == salt and rec["exit_code"] == 0
        inputs.append(log)
        inputs.extend(ARCH / "runs" / f"{kind}_{tag}.csv" for kind in ("episodes", "status", "diagnostics"))
    return {str(f.relative_to(ROOT)): sha(f) for f in inputs}


def sources():
    files = [*(WARE / name for name in ("model.jl", "filter.jl", "policies.jl", "run.jl",
               "recovery.jl", "recovery_suite.jl", "validate_known_payload.jl", "analyze.jl",
               "env/Project.toml", "env/Manifest.toml")),
             HERE / "PLAN.md", HERE / "run.py", HERE / "analyze.jl",
             HERE.parent / "seed_statistics.jl", HERE.parent / "hostguard.py", ROOT / "Project.toml",
             ROOT / "WareHouse/Project.toml", *(ROOT / "src").glob("*.jl"), *(ROOT / "ext").rglob("*.jl"),
             *(ROOT / "WareHouse/src").glob("*.jl"), *(ROOT / "WareHouse/generated").glob("*.jl")]
    return {str(f.relative_to(ROOT)): sha(f) for f in sorted(files)}


def verify_chunk(job):
    label, _, first, last = job
    tag = f"{label}_{first}-{last}"
    for kind in ("status", "episodes"):
        with (OUT / "runs" / f"{kind}_{tag}.csv").open() as f:
            rows = list(csv.DictReader(f))
        assert [int(r["seed_index"]) for r in rows] == list(range(first, last + 1))
        assert all(r["policy"] == label for r in rows)
        if kind == "status":
            failures = [r for r in rows if r["status"] != "complete"]
            if failures:
                raise RuntimeError(f"{tag}: {failures}")


def main(stage):
    manifest_file = OUT / "manifest.json"
    version = subprocess.check_output([JULIA, "--version"], text=True).strip()
    assert version == "julia version 1.12.6", version
    if stage == "pilot":
        (OUT / "runs").mkdir(parents=True, exist_ok=False)
        (OUT / "logs").mkdir()
        source_hashes = sources()
        for rel in source_hashes:
            target = OUT / "source-at-launch" / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / rel, target)
        manifest = {"started_unix": time.time(), "head": subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(), "host": platform.node(),
            "platform": platform.platform(), "julia": version, "executable": JULIA,
            "depot": os.environ.get("JULIA_DEPOT_PATH"), "worker_environment": SETTINGS,
            "command": [JULIA, "--startup-file=no", f"--project={WARE / 'env'}", str(WARE / "recovery_suite.jl")],
            "source_sha256": source_hashes, "archive_sha256": archive_inputs(),
            "declared_jobs": JOBS, "jobs": [], "stages": {}}
        jobs = JOBS[:1]
    else:
        manifest = json.loads(manifest_file.read_text())
        assert sources() == manifest["source_sha256"] and archive_inputs() == manifest["archive_sha256"]
        verify_chunk(JOBS[0])
        assert manifest["stages"]["pilot"]["successful"]
        jobs = JOBS[1:]

    info = {"available_gib": mem_available_gb(), "available_cpus": len(os.sched_getaffinity(0)),
            "load_1min": os.getloadavg()[0], "started_unix": time.time()}
    manifest["stages"][stage] = info
    write_json(manifest_file, manifest)

    def start(job):
        label, salt, first, last = job
        stem = f"{label}_{first}-{last}"
        if (OUT / "runs" / f"status_{stem}.csv").exists():
            raise FileExistsError(stem)
        env = os.environ | SETTINGS | {"LABEL": label, "POLICY_SALT": salt, "FIRST": str(first),
                                      "LAST": str(last), "OUT": str(OUT / "runs")}
        proc, log = popen(manifest["command"], env, ROOT, OUT / "logs" / (stem + ".log"))
        return proc, (log, time.time())

    def finish(job, ctx, rc):
        log, started = ctx
        log.close()
        label, salt, first, last = job
        record = dict(label=label, salt=salt, first=first, last=last, exit_code=rc,
                      elapsed_s=time.time() - started)
        manifest["jobs"].append(record)
        write_json(manifest_file, manifest)
        print(record, flush=True)
        return record

    guard = Guard(OUT / "logs")
    records, finished = guard.run(jobs, start, finish)
    assert finished and len(records) == len(jobs) and all(r["exit_code"] == 0 for r in records)
    for job in jobs:
        verify_chunk(job)
    info.update(successful=True, elapsed_s=time.time() - info["started_unix"])
    if stage == "remaining":
        manifest["run_sha256"] = {f.name: sha(f) for f in sorted((OUT / "runs").iterdir())}
    write_json(manifest_file, manifest)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("pilot", "remaining"))
    main(parser.parse_args().stage)
