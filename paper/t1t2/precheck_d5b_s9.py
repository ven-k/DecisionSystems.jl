"""Pre-launch checks for ce-margin-v1/PLAN.md (crack) and probing-v1/PLAN.md (warehouse).

    JULIA_BIN=/path/to/julia python3 paper/t1t2/precheck_d5b_s9.py

Runs regression seeds with the new code and compares `ret` and `actions` with
the archived runs, runs the unit checks, and runs the smoke/timing episodes.
Writes <plan dir>/precheck/{runs,logs,result.json}. Launches nothing else.
"""
import csv, json, os, pathlib, platform, sys, time
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from hostguard import Guard, popen

ROOT = pathlib.Path(__file__).resolve().parents[2]
ENVDIR = ROOT / 'WareHouse/warehouse_robots/env'
JULIA = os.environ['JULIA_BIN']
R2, R3 = '11400714819323198485', '13787848793156543929'
CR = dict(suite=ROOT / 'examples/crack_inspection/recovery_suite.jl', out=ROOT / 'paper/t1t2/ce-margin-v1/precheck')
WH = dict(suite=ROOT / 'WareHouse/warehouse_robots/recovery_suite.jl', out=ROOT / 'paper/t1t2/probing-v1/precheck')

# (batch, kind, policy, label, salt, first, last)
JOBS = [
    (CR, 'regress', 'planner', 'planner', '0', 1, 3),
    (CR, 'regress', 'ce-mean', 'ce-mean', '0', 1, 3),
    (CR, 'regress', 'planner-olf-cm', 'planner-olf-cm', '0', 1, 3),
    (CR, 'regress', 'planner', 'planner-r2', R2, 1, 3),
    (CR, 'regress', 'planner', 'planner', '0', 201, 203),
    (CR, 'smoke', 'ce-q50', 'ce-q50', '0', 1, 2),
    (CR, 'smoke', 'ce-q100', 'ce-q100', '0', 1, 2),
    (WH, 'regress', 'planner', 'planner', '0', 1, 3),
    (WH, 'regress', 'planner-olf-cm', 'planner-olf-cm', '0', 1, 3),
    (WH, 'regress', 'planner', 'planner-r2', R2, 1, 3),
    (WH, 'smoke', 'planner-d3', 'planner-d3', '0', 1, 1),
    (WH, 'smoke', 'planner-olf-cm-d3', 'planner-olf-cm-d3', '0', 1, 1),
    (WH, 'smoke', 'planner-sl', 'planner-sl', '0', 1, 1),
    (WH, 'smoke', 'planner-olf-cm-sl', 'planner-olf-cm-sl', '0', 1, 1),
]
UNITS = [(CR, ROOT / 'examples/crack_inspection/validate_ce_quantile.jl'),
         (WH, ROOT / 'WareHouse/warehouse_robots/validate_sensor_leaves.jl')]
ARCHIVE = {('crack', False): ROOT / 'paper/t1t2/corrected-v1/crack/runs',
           ('crack', True): ROOT / 'paper/t1t2/confirm-v1/crack/runs',
           ('warehouse', False): ROOT / 'paper/t1t2/corrected-v1/warehouse/runs'}


def rows(p):
    with open(p) as f: return list(csv.DictReader(f))


def episodes(d):
    out = {}
    for f in pathlib.Path(d).glob('episodes_*.csv'):
        for r in rows(f): out[(r['policy'], int(r['seed_index']))] = r
    return out


def start(spec):
    kind, b, cmd, env, log, meta = spec
    (b['out'] / 'logs').mkdir(parents=True, exist_ok=True)
    p, fh = popen([JULIA, '--startup-file=no', f'--project={ENVDIR}', *cmd],
                  os.environ | env | {'JULIA_NUM_THREADS': '1'}, ROOT, b['out'] / 'logs' / log)
    return p, (fh, time.time())


def finish(spec, ctx, rc):
    kind, b, cmd, env, log, meta = spec
    fh, t0 = ctx; fh.close(); el = time.time() - t0
    print(kind, log, 'exit', rc, round(el), 's', flush=True)
    return dict(meta, kind=kind, batch=str(b['out']), exit_code=rc, elapsed_s=el)


def main():
    for b in (CR, WH):
        assert not (b['out'] / 'runs').exists(), f'refusing to overwrite {b["out"]}'
    specs = []
    for b, kind, policy, label, salt, first, last in JOBS:
        env = {'OUT': str(b['out'] / 'runs'), 'POLICY': policy, 'LABEL': label, 'POLICY_SALT': salt,
               'FIRST': str(first), 'LAST': str(last)}
        specs.append((kind, b, [str(b['suite'])], env, f'{label}_{first}-{last}.log',
                      dict(policy=policy, label=label, salt=salt, first=first, last=last)))
    for b, path in UNITS:
        specs.append(('unit', b, [str(path)], {}, f'{path.stem}.log', dict(test=str(path.relative_to(ROOT)))))
    specs.sort(key=lambda x: x[0] != 'smoke' or '-d3' not in x[5].get('label', ''))   # longest first
    guard = Guard(ROOT / 'paper/t1t2/precheck-guard')
    results, ok = guard.run(specs, start, finish)
    if not ok:
        print('STOPPED by host guard; see paper/t1t2/precheck-guard/', flush=True); return
    jobs = [r for r in results if r['kind'] != 'unit']; units = [r for r in results if r['kind'] == 'unit']
    for b, name in ((CR, 'crack'), (WH, 'warehouse')):
        new = episodes(b['out'] / 'runs')
        mine = [j for j in jobs if j['batch'] == str(b['out'])]
        regress, smoke = [], []
        for j in mine:
            for i in range(j['first'], j['last'] + 1):
                r = new.get((j['label'], i))
                if j['kind'] == 'regress':
                    a = episodes(ARCHIVE[(name, i > 200)]).get((j['label'], i))
                    ok = r is not None and a is not None and r['ret'] == a['ret'] and r['actions'] == a['actions']
                    regress.append(dict(label=j['label'], seed_index=i, match=ok, new_ret=r and r['ret'], archived_ret=a and a['ret']))
                else:
                    blocks = r and int(r['blocks'])
                    wall = r and float(r['wall_s'])
                    smoke.append(dict(label=j['label'], seed_index=i, complete=r is not None, ret=r and r['ret'],
                                      blocks=blocks, wall_s=wall, s_per_decision=r and wall / blocks,
                                      actions=r and r['actions']))
        res = dict(host=platform.node(), finished_unix=time.time(),
                   regression_all_match=all(x['match'] for x in regress), regression=regress, smoke=smoke,
                   units=[u for u in units if u['batch'] == str(b['out'])], jobs=mine)
        (b['out'] / 'result.json').write_text(json.dumps(res, indent=2) + '\n')
        print(name, 'regression', res['regression_all_match'], 'units', [u['exit_code'] for u in res['units']], flush=True)
        for s in smoke: print(' ', s['label'], s['seed_index'], 'ret', s['ret'], 'blocks', s['blocks'],
                              's/decision', s['s_per_decision'] and round(s['s_per_decision'], 2), flush=True)


if __name__ == '__main__':
    main()
