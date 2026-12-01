"""Fresh-seed confirmation batch for the crack primaries (confirm-v1/PLAN.md).

Run from the repository root with JULIA_BIN set to the Julia 1.12.6 binary:

    JULIA_BIN=/path/to/julia WORKERS=24 python3 paper/t1t2/run_fresh_confirmation.py

Refuses to overwrite results. Snapshots and hashes every executed source,
launches the declared jobs, validates completeness and filter invariants,
compares known-C with the state oracle, then runs the frozen analyzer.
"""
import collections, concurrent.futures, csv, hashlib, json, os, pathlib, shutil, subprocess, time

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / 'paper/t1t2/confirm-v1/crack'
PLAN = ROOT / 'paper/t1t2/confirm-v1/PLAN.md'
ENVDIR = ROOT / 'WareHouse/warehouse_robots/env'
SUITE = ROOT / 'examples/crack_inspection/recovery_suite.jl'
FIRST, LAST = 201, 400
CHUNKS = [201, 251, 301, 351]
BELIEF = ['planner', 'planner-olf', 'planner-olf-cm', 'ce-mean', 'ce-map', 'prior-c', 'oracle-c', 'oracle-state']
SALTS = ['0', '11400714819323198485']
INCUMBENTS = ['run-to-failure', 'periodic', 'always-inspect']
MANIFEST_SHA = 'a54c8df76172257b603027f9a62df83bf7e2af3c24f6e7cea9ff97757c565e7c'
POLICIES_SHA = '9b645a5553a307b5ef232be23e159ec1a655b5ff5fc61477acc75cd9958a078c'  # comment-only edit, recorded
JULIA = os.environ['JULIA_BIN']
WORKERS = int(os.environ.get('WORKERS', '24'))


def sha(p): return hashlib.sha256(pathlib.Path(p).read_bytes()).hexdigest()
def rows(p):
    with open(p) as f: return list(csv.DictReader(f))


def preflight():
    assert PLAN.exists(), 'PLAN.md must exist before launch'
    assert 'pending' not in PLAN.read_text().split('## Declared runs')[0], 'record the pre-launch check results in PLAN.md first'
    assert sha(ENVDIR / 'Manifest.toml') == MANIFEST_SHA, 'environment Manifest changed'
    frozen = ROOT / 'paper/t1t2/corrected-v1/crack/source-at-launch/examples/crack_inspection'
    for f in sorted(frozen.glob('*.jl')):
        live = ROOT / 'examples/crack_inspection' / f.name
        if f.name == 'policies.jl':
            assert sha(live) == POLICIES_SHA, 'policies.jl differs from the recorded comment-only edit'
        elif f.name != 'analyze.jl':
            assert sha(live) == sha(f), f'{f.name} differs from the corrected-suite source'
    v = subprocess.check_output([JULIA, '--startup-file=no', '--version'], text=True).strip()
    assert v == 'julia version 1.12.6', v
    assert not (OUT / 'runs').exists() or not list((OUT / 'runs').glob('episodes_*')), 'refusing to overwrite results'
    return v


def snapshot(dest):
    paths = sorted([*ROOT.glob('examples/crack_inspection/*.jl'), ROOT / 'paper/t1t2/seed_statistics.jl',
                    pathlib.Path(__file__).resolve(), PLAN, ENVDIR / 'Project.toml', ENVDIR / 'Manifest.toml'])
    hashes = {str(p.relative_to(ROOT)): sha(p) for p in paths}
    for p in paths:
        q = dest / p.relative_to(ROOT); q.parent.mkdir(parents=True, exist_ok=True); shutil.copyfile(p, q)
    return hashes


def launch(job):
    policy, label, salt, first, out = job
    last = first + 49
    env = os.environ | {'OUT': str(out), 'POLICY': policy, 'LABEL': label, 'POLICY_SALT': salt,
                        'FIRST': str(first), 'LAST': str(last), 'JULIA_NUM_THREADS': '1'}
    stem = f'{label}_{first}-{last}'
    (out / 'logs').mkdir(parents=True, exist_ok=True)
    rec = {'policy': policy, 'label': label, 'salt': salt, 'first': first, 'last': last, 'started_unix': time.time()}
    with (out / 'logs' / f'{stem}.log').open('w') as log:
        r = subprocess.run(['nice', '-n', '19', JULIA, '--startup-file=no', f'--project={ENVDIR}', str(SUITE)],
                           env=env, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
    rec |= {'exit_code': r.returncode, 'elapsed_s': time.time() - rec['started_unix']}
    (out / 'logs' / f'{stem}.json').write_text(json.dumps(rec, indent=2) + '\n')
    print(label, first, last, r.returncode, round(rec['elapsed_s'], 1), flush=True)
    return rec


def validate(manifest):
    runs, known = OUT / 'runs', OUT / 'known-c'
    expected = set(range(FIRST, LAST + 1))
    labels = [p + s for p in BELIEF for s in ('', '-r2')] + INCUMBENTS
    status = [r for f in runs.glob('status_*.csv') for r in rows(f)]
    by = collections.defaultdict(list)
    for r in status: by[r['policy']].append(int(r['seed_index']))
    complete_sets = all(sorted(by[l]) == sorted(expected) for l in labels)
    kstatus = [r for f in known.glob('status_*.csv') for r in rows(f)]
    n_complete = sum(r['status'] == 'complete' for r in status + kstatus)
    manifest['completed_episodes'] = n_complete
    manifest['support_failures'] = sum(r['status'] == 'support_failure' for r in status + kstatus)
    manifest['numerical_errors'] = sum(r['status'] == 'numerical_error' for r in status + kstatus)
    eps = collections.defaultdict(dict)
    for d in (runs, known):
        for f in d.glob('episodes_*.csv'):
            for r in rows(f):
                k = int(r['seed_index']); assert k not in eps[r['policy']]; eps[r['policy']][k] = r
    mismatches = []
    for i in sorted(expected):
        k = eps.get('known-c', {}).get(i)
        for name in ('oracle-state', 'oracle-state-r2'):
            o = eps.get(name, {}).get(i)
            if k is None or o is None or k['actions'] != o['actions'] or abs(float(k['ret']) - float(o['ret'])) > 1e-8:
                mismatches.append({'seed_index': i, 'oracle': name})
    (known / 'comparison.json').write_text(json.dumps({'seeds': len(expected), 'comparisons': 2 * len(expected), 'mismatches': mismatches}, indent=2) + '\n')
    decisions, maxmass, recoveries = 0, 0.0, []
    for f in sorted(runs.glob('diagnostics_*.csv')):
        for r in rows(f):
            decisions += 1
            if r.get('recovered') == 'true': recoveries.append(r)
            assert r['support_failure'] == 'false' or r.get('recovered') == 'true', f'unrecovered support failure in {f.name}'
            maxmass = max(maxmass, float(r['root_terminal_mass']), float(r['terminal_mass']))
    with (OUT / 'recoveries.csv').open('w', newline='') as f:
        fields = ['policy', 'seed_index', 'block', 'removed_terminal_mass', 'surviving_count', 'recovery_proposals', 'recovery_candidates', 'recovery_ess']
        w = csv.DictWriter(f, fieldnames=fields, extrasaction='ignore'); w.writeheader(); w.writerows(recoveries)
    manifest['diagnostics'] = {'decisions': decisions, 'max_live_root_terminal_mass': maxmass,
                               'recovered_depletion_events': len(recoveries),
                               'affected_episodes': len({(r['policy'], r['seed_index']) for r in recoveries}),
                               'known_c_comparisons': 2 * len(expected), 'known_c_mismatches': len(mismatches)}
    total = len(labels) * len(expected) + len(expected)
    ok = complete_sets and n_complete == total and maxmass == 0 and all(j['exit_code'] == 0 for j in manifest['jobs'])
    manifest['status'] = 'complete' if ok else 'incomplete'
    manifest['result_sha256'] = {str(p.relative_to(OUT)): sha(p) for d in (runs, known) for p in sorted(d.glob('*.csv'))}
    return ok and not mismatches


def analyze():
    env = os.environ | {'CORRECTED': '1', 'FRESH_SEEDS': '1', 'SEED_FIRST': str(FIRST), 'SEED_LAST': str(LAST),
                        'RUNS': str(OUT / 'runs'), 'OUT': str(OUT), 'JULIA_NUM_THREADS': '1'}
    with (OUT / 'analysis.log').open('w') as log:
        r = subprocess.run([JULIA, '--startup-file=no', f'--project={ENVDIR}', str(ROOT / 'examples/crack_inspection/analyze.jl')],
                           env=env, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
    outputs = {p.name: sha(p) for p in sorted(OUT.glob('*')) if p.is_file() and p.suffix in ('.md', '.csv')}
    (OUT / 'analysis_manifest.json').write_text(json.dumps({
        'generated_unix': time.time(), 'exit_code': r.returncode,
        'analysis_source_sha256': {s: sha(ROOT / s) for s in ['examples/crack_inspection/analyze.jl', 'paper/t1t2/seed_statistics.jl']},
        'env': {k: env[k] for k in ['CORRECTED', 'FRESH_SEEDS', 'SEED_FIRST', 'SEED_LAST']},
        'output_sha256': outputs}, indent=2) + '\n')
    return r.returncode


def main():
    version = preflight()
    OUT.mkdir(parents=True, exist_ok=True)
    hashes = snapshot(OUT / 'source-at-launch')
    manifest = {'baseline': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
                'host': os.uname().nodename, 'julia': version, 'plan_sha256': sha(PLAN),
                'source_sha256': hashes, 'seeds': [FIRST, LAST], 'salts': SALTS, 'belief_policies': BELIEF,
                'incumbents': {'run-to-failure': None, 'periodic': [2, .004], 'always-inspect': .010},
                'primary_family': ['planner - ce-mean', 'planner - planner-olf-cm'],
                'primary_rule': 'mean > 0 and Holm-adjusted two-sided paired-t p < 0.05',
                'workers': WORKERS, 'started_unix': time.time(), 'status': 'running'}
    path = OUT / 'manifest.json'; path.write_text(json.dumps(manifest, indent=2) + '\n')
    runs, known = OUT / 'runs', OUT / 'known-c'
    jobs = [(p, p + ('' if j == 0 else '-r2'), s, c, runs) for j, s in enumerate(SALTS) for p in BELIEF for c in CHUNKS]
    jobs += [(p, p, '0', c, runs) for p in INCUMBENTS for c in CHUNKS]
    jobs += [('known-c', 'known-c', '0', c, known) for c in CHUNKS]
    # Longest jobs first so the tail is short.
    cost = {'planner': 6.2, 'oracle-c': 6.0, 'prior-c': 5.9, 'planner-olf-cm': 5.6, 'oracle-state': 4.9, 'known-c': 4.9}
    jobs.sort(key=lambda j: -cost.get(j[0], 1.0))
    with concurrent.futures.ThreadPoolExecutor(max_workers=WORKERS) as pool:
        manifest['jobs'] = list(pool.map(launch, jobs))
    manifest['elapsed_s'] = time.time() - manifest['started_unix']
    valid = validate(manifest)
    path.write_text(json.dumps(manifest, indent=2) + '\n')
    print('status', manifest['status'], 'known-c mismatches', manifest['diagnostics']['known_c_mismatches'], flush=True)
    if valid:
        print('analysis exit', analyze(), flush=True)
    else:
        print('not analysed: batch incomplete or oracle mismatch; see manifest.json', flush=True)


if __name__ == '__main__':
    main()
