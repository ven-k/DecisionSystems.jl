"""Deviation 1 of confirm-v1/PLAN.md: rerun only the two fixed incumbents.

Archives the failed periodic/always-inspect files, reruns them on seeds
201-400 with the one-line run.jl trace fix, then applies the launcher's own
completeness check, known-C comparison and frozen analysis.

    JULIA_BIN=/path/to/julia python3 paper/t1t2/resume_fresh_incumbents.py
"""
import concurrent.futures, importlib.util, json, pathlib, shutil, time

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('fresh', HERE / 'run_fresh_confirmation.py')
F = importlib.util.module_from_spec(spec); spec.loader.exec_module(F)

RUNJL_LAUNCH = '483803141a7befff6cfc5b261d8a8225e08590f164de599f0ababb1d53637d91'
RUNJL_FIXED = 'acb1582da88e6d936d2bf4b8f1a095fcc3454041ec1bc40be82058e0940cceae'
REDO = ['periodic', 'always-inspect']


def main():
    path = F.OUT / 'manifest.json'
    manifest = json.loads(path.read_text())
    assert manifest['status'] == 'incomplete' and 'deviation_1' not in manifest
    runjl = 'examples/crack_inspection/run.jl'
    assert manifest['source_sha256'][runjl] == RUNJL_LAUNCH and F.sha(F.ROOT / runjl) == RUNJL_FIXED
    for rel, h in manifest['source_sha256'].items():
        if rel not in (runjl, 'paper/t1t2/confirm-v1/PLAN.md'):
            assert F.sha(F.ROOT / rel) == h, f'{rel} changed since launch'
    assert 'Deviation 1' in F.PLAN.read_text()
    archive = F.OUT / 'attempt-incumbents-trace-bug'; archive.mkdir()
    moved = []
    for d in (F.OUT / 'runs', F.OUT / 'runs' / 'logs'):
        for p in sorted(d.iterdir()):
            if p.is_file() and any(f'_{n}_' in p.name or p.name.startswith(f'{n}_') for n in REDO):
                q = archive / p.relative_to(F.OUT / 'runs'); q.parent.mkdir(parents=True, exist_ok=True)
                shutil.move(str(p), str(q)); moved.append(str(p.relative_to(F.OUT)))
    superseded = [j for j in manifest['jobs'] if j['label'] in REDO]
    jobs = [(n, n, '0', c, F.OUT / 'runs') for n in REDO for c in F.CHUNKS]
    with concurrent.futures.ThreadPoolExecutor(max_workers=len(jobs)) as pool:
        redone = list(pool.map(F.launch, jobs))
    manifest['jobs'] = [j for j in manifest['jobs'] if j['label'] not in REDO] + redone
    manifest['deviation_1'] = {
        'recorded_in': 'confirm-v1/PLAN.md, section "Deviation 1"', 'plan_sha256_after': F.sha(F.PLAN),
        'run_jl_sha256': {'launch': RUNJL_LAUNCH, 'fixed': RUNJL_FIXED},
        'cause': 'trace merge of observe! return value; incumbents return Int/Float64',
        'dev_seed_equivalence': 'incumbent-fixcheck: actions 200/200 equal, |dret| <= 5e-9, both incumbents',
        'archived_files': moved, 'superseded_jobs': superseded, 'resumed_unix': time.time()}
    valid = F.validate(manifest)
    path.write_text(json.dumps(manifest, indent=2) + '\n')
    print('status', manifest['status'], 'known-c mismatches', manifest['diagnostics']['known_c_mismatches'], flush=True)
    print('analysis exit', F.analyze() if valid else 'not run', flush=True)


if __name__ == '__main__':
    main()
