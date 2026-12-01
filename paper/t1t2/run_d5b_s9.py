"""Launch ce-margin-v1 (crack, D5b) then probing-v1 (warehouse, §9) under one host guard.

    JULIA_BIN=/path/to/julia python3 paper/t1t2/run_d5b_s9.py [crack|warehouse|both]

One queue, crack jobs first. hostguard.Guard caps our jobs at 48, yields to
other load, and kills everything if MemAvailable falls to 50 GB. Each batch is
validated and analysed (frozen analyzer) as soon as its last job finishes.
Refuses to run before PLAN.md records the pre-launch checks, or to overwrite.
"""
import csv, hashlib, json, os, pathlib, shutil, subprocess, sys, threading, time
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from hostguard import CORE_CAP, MIN_AVAIL_GB, Guard, popen

ROOT = pathlib.Path(__file__).resolve().parents[2]
ENVDIR = ROOT / 'WareHouse/warehouse_robots/env'
MANIFEST_SHA = 'a54c8df76172257b603027f9a62df83bf7e2af3c24f6e7cea9ff97757c565e7c'
JULIA = os.environ['JULIA_BIN']
R2, R3 = '11400714819323198485', '13787848793156543929'

CRACK = dict(name='crack', dir=ROOT / 'paper/t1t2/ce-margin-v1', suite=ROOT / 'examples/crack_inspection/recovery_suite.jl',
             analyzer='paper/t1t2/ce-margin-v1/analyze_ce_margin.jl',
             sources=['examples/crack_inspection/*.jl'],
             jobs=[(q, q + sfx, salt, f, f + 49) for sfx, salt in (('', '0'), ('-r2', R2))
                   for q in ('ce-q50', 'ce-q75', 'ce-q90', 'ce-q95', 'ce-q100') for f in range(1, 401, 50)])
WARE = dict(name='warehouse', dir=ROOT / 'paper/t1t2/probing-v1', suite=ROOT / 'WareHouse/warehouse_robots/recovery_suite.jl',
            analyzer='paper/t1t2/probing-v1/analyze_probing.jl',
            sources=['WareHouse/warehouse_robots/*.jl'],
            jobs=[(p, p + sfx, salt, f, f + 9) for p in ('planner-d3', 'planner-olf-cm-d3')
                  for sfx, salt in (('', '0'), ('-r2', R2), ('-r3', R3)) for f in range(1, 201, 10)]
                 + [(p, p + sfx, salt, f, f + 49) for p in ('planner-sl', 'planner-olf-cm-sl')
                    for sfx, salt in (('', '0'), ('-r2', R2), ('-r3', R3)) for f in range(1, 201, 50)])


def sha(p): return hashlib.sha256(pathlib.Path(p).read_bytes()).hexdigest()
def rows(p):
    with open(p) as f: return list(csv.DictReader(f))


def preflight(b):
    plan = b['dir'] / 'PLAN.md'
    checks = plan.read_text().split('## Checks before launch')[1].split('## Cost')[0]
    assert 'pending' not in checks, f'{plan}: record the pre-launch check results first'
    assert json.loads((b['dir'] / 'precheck/result.json').read_text())['regression_all_match'], 'pre-check regression failed'
    assert not (b['dir'] / 'runs').exists(), f'refusing to overwrite {b["dir"]}/runs'


def snapshot(b):
    paths = sorted({p for g in b['sources'] for p in ROOT.glob(g)} | {
        ROOT / 'paper/t1t2/seed_statistics.jl', ROOT / b['analyzer'], b['dir'] / 'PLAN.md',
        pathlib.Path(__file__).resolve(), ROOT / 'paper/t1t2/hostguard.py', ENVDIR / 'Project.toml', ENVDIR / 'Manifest.toml'})
    for p in paths:
        q = b['dir'] / 'source-at-launch' / p.relative_to(ROOT); q.parent.mkdir(parents=True, exist_ok=True); shutil.copyfile(p, q)
    return {str(p.relative_to(ROOT)): sha(p) for p in paths}


def validate(b, records):
    runs = b['dir'] / 'runs'
    status = [r for f in runs.glob('status_*.csv') for r in rows(f)]
    expected = sum(j[4] - j[3] + 1 for j in b['jobs'])
    decisions, maxmass, recovered, unrecovered = 0, 0.0, 0, 0
    for f in sorted(runs.glob('diagnostics_*.csv')):
        for r in rows(f):
            decisions += 1
            rec = r.get('recovered') == 'true'; recovered += rec
            unrecovered += r.get('support_failure') == 'true' and not rec
            for k in ('root_terminal_mass', 'terminal_mass'):
                if r.get(k) not in (None, ''): maxmass = max(maxmass, float(r[k]))
    out = dict(episodes_expected=expected, status_rows=len(status),
               complete=sum(r['status'] == 'complete' for r in status),
               support_failures=sum(r['status'] == 'support_failure' for r in status),
               numerical_errors=sum(r['status'] == 'numerical_error' for r in status),
               decisions=decisions, max_live_terminal_mass=maxmass, recovered_depletion_events=recovered,
               unrecovered_support_failures=unrecovered, nonzero_exit_jobs=sum(r['exit_code'] != 0 for r in records))
    out['ok'] = (out['complete'] == expected == out['status_rows'] and maxmass == 0 and unrecovered == 0
                 and out['nonzero_exit_jobs'] == 0)
    return out


def close_batch(b, records, manifest):
    manifest['jobs'] = records
    manifest['finished_unix'] = time.time(); manifest['elapsed_s'] = manifest['finished_unix'] - manifest['started_unix']
    manifest['validation'] = v = validate(b, records)
    manifest['status'] = 'complete' if v['ok'] else 'incomplete'
    manifest['result_sha256'] = {p.name: sha(p) for p in sorted((b['dir'] / 'runs').glob('*.csv'))}
    (b['dir'] / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(b['name'], 'validation', json.dumps(v), flush=True)
    if not v['ok']:
        print(b['name'], 'not analysed: batch incomplete; see manifest.json', flush=True); return
    with (b['dir'] / 'analysis.log').open('w') as log:
        rc = subprocess.run([JULIA, '--startup-file=no', f'--project={ENVDIR}', str(ROOT / b['analyzer'])],
                            env=os.environ | {'JULIA_NUM_THREADS': '1'}, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT).returncode
    outputs = {p.name: sha(p) for p in sorted(b['dir'].glob('*')) if p.is_file() and p.suffix in ('.md', '.csv') and p.name != 'PLAN.md'}
    (b['dir'] / 'analysis_manifest.json').write_text(json.dumps({'exit_code': rc, 'generated_unix': time.time(),
        'analyzer_sha256': sha(ROOT / b['analyzer']), 'output_sha256': outputs}, indent=2) + '\n')
    print(b['name'], 'analysis exit', rc, flush=True)


def main():
    which = sys.argv[1] if len(sys.argv) > 1 else 'both'
    batches = {'crack': [CRACK], 'warehouse': [WARE], 'both': [CRACK, WARE]}[which]
    assert sha(ENVDIR / 'Manifest.toml') == MANIFEST_SHA, 'environment Manifest changed'
    v = subprocess.check_output([JULIA, '--startup-file=no', '--version'], text=True).strip()
    assert v == 'julia version 1.12.6', v
    for b in batches: preflight(b)
    head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
    manifests, pending, records, specs = {}, {}, {}, []
    for b in batches:
        (b['dir'] / 'runs').mkdir(parents=True); (b['dir'] / 'logs').mkdir(exist_ok=True)
        manifests[b['name']] = m = {'baseline': head, 'host': os.uname().nodename, 'julia': v,
            'plan_sha256': sha(b['dir'] / 'PLAN.md'), 'source_sha256': snapshot(b),
            'guard': {'core_cap': CORE_CAP, 'min_mem_available_gb': MIN_AVAIL_GB, 'nice': 19},
            'declared_jobs': len(b['jobs']), 'started_unix': time.time(), 'status': 'running'}
        (b['dir'] / 'manifest.json').write_text(json.dumps(m, indent=2) + '\n')
        pending[b['name']] = len(b['jobs']); records[b['name']] = []
        specs += [(b, j) for j in b['jobs']]
    lock = threading.Lock()

    def start(spec):
        b, (policy, label, salt, first, last) = spec
        env = os.environ | {'OUT': str(b['dir'] / 'runs'), 'POLICY': policy, 'LABEL': label, 'POLICY_SALT': salt,
                            'FIRST': str(first), 'LAST': str(last), 'JULIA_NUM_THREADS': '1'}
        p, fh = popen([JULIA, '--startup-file=no', f'--project={ENVDIR}', str(b['suite'])], env, ROOT,
                      b['dir'] / 'logs' / f'{label}_{first}-{last}.log')
        return p, (fh, time.time())

    def finish(spec, ctx, rc):
        b, (policy, label, salt, first, last) = spec
        fh, t0 = ctx; fh.close()
        rec = dict(policy=policy, label=label, salt=salt, first=first, last=last, exit_code=rc, elapsed_s=time.time() - t0)
        print(b['name'], label, first, last, 'exit', rc, round(rec['elapsed_s']), 's', flush=True)
        with lock:
            records[b['name']].append(rec); pending[b['name']] -= 1
            last_one = pending[b['name']] == 0 and not guard.stopped.is_set()
        if last_one:
            threading.Thread(target=close_batch, args=(b, records[b['name']], manifests[b['name']])).start()
        return rec

    guard = Guard(ROOT / 'paper/t1t2/d5b-s9-guard')
    _, ok = guard.run(specs, start, finish)
    if not ok:
        for b in batches:
            m = manifests[b['name']]
            if m['status'] == 'running':
                m |= {'status': 'stopped_by_guard', 'jobs': records[b['name']], 'stopped_unix': time.time()}
                (b['dir'] / 'manifest.json').write_text(json.dumps(m, indent=2) + '\n')
        print('STOPPED by host guard; see paper/t1t2/d5b-s9-guard/', flush=True)


if __name__ == '__main__':
    main()
