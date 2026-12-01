"""Launch the frozen comparison after run.jl prepare has saved the grid."""
import hashlib
import json
import os
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE.parent))
from hostguard import Guard, popen

grid = Path(sys.argv[1]).resolve()
binary = os.environ.get("JULIA_BIN", "julia")
out = HERE / "runs"
out.mkdir(exist_ok=True)
inputs = [
    HERE / "PLAN.md", HERE / "run.jl", HERE / "periodic-grid.csv", Path(__file__).resolve(),
    *(ROOT / "examples/crack_inspection" / f for f in ("run.jl","model.jl","filter.jl","policies.jl","history.jl")),
    *(ROOT / "WareHouse/warehouse_robots/env" / f for f in ("Project.toml","Manifest.toml")),
    *sorted((ROOT / "src").glob("*.jl")),
]
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
manifest = {str(f.relative_to(ROOT)): digest(f) for f in inputs}
manifest["serialized_grid_sha256"] = digest(grid)
archive = HERE / "launch-hashes.json"
if archive.exists():
    assert json.loads(archive.read_text()) == manifest
else:
    archive.write_text(json.dumps(manifest, indent=2) + "\n")

jobs = [(salt, i, min(i+16,600)) for salt in ("0","11400714819323198485") for i in range(201,601,17)]
def start(job):
    salt, first, last = job
    stem = f"{salt}_{first}-{last}"
    dest = out / (stem + ".csv")
    if dest.exists():
        raise FileExistsError(dest)
    return popen([binary, "--startup-file=no", "--threads=1", "--project=WareHouse/warehouse_robots/env",
                  str(HERE/"run.jl"), "run", str(grid), str(first), str(last), str(dest)],
                 os.environ | {"POLICY_SALT":salt}, ROOT, out/(stem+".log"))
def finish(job, log, code):
    log.close()
    print(job, code, flush=True)
    return code
codes, ok = Guard(out).run(jobs, start, finish)
assert ok and len(codes)==len(jobs) and not any(codes)
