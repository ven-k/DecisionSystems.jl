"""Validate every declared status, oracle replay and budget record before reporting."""
import csv, collections, hashlib, json, pathlib, statistics
ROOT=pathlib.Path(__file__).resolve().parents[2]
OUT=ROOT/'paper/t1t2/corrected-v1/crack'
def read(path):
    with path.open() as f: return list(csv.DictReader(f))
def main():
    manifest=json.loads((OUT/'manifest.json').read_text())
    statuses=[r for f in (OUT/'runs').glob('status_*.csv') for r in read(f)]
    assert len(statuses)==3200 and all(r['status']=='complete' for r in statuses),'suite incomplete'
    counts=collections.Counter(r['policy'] for r in statuses)
    assert set(counts.values())=={200} and len(counts)==16
    known_status=[r for f in (OUT/'known-c').glob('status_*.csv') for r in read(f)]
    assert len(known_status)==200 and all(r['status']=='complete' for r in known_status)
    eps=collections.defaultdict(dict)
    for directory in ['runs','known-c']:
        for f in (OUT/directory).glob('episodes_*.csv'):
            for r in read(f):
                key=int(r['seed_index']);assert key not in eps[r['policy']]
                eps[r['policy']][key]=r
    mismatches=[]
    for i in range(1,201):
        k=eps['known-c'][i]
        for name in ['oracle-state','oracle-state-r2']:
            o=eps[name][i]
            if k['actions']!=o['actions'] or abs(float(k['ret'])-float(o['ret']))>1e-8:
                mismatches.append({'seed_index':i,'oracle':name,'known_actions':k['actions'],'oracle_actions':o['actions'],'return_difference':float(k['ret'])-float(o['ret'])})
    (OUT/'known-c/comparison.json').write_text(json.dumps({'seeds':200,'comparisons':400,'mismatches':mismatches},indent=2)+'\n')
    assert not mismatches,'diagnose informed-oracle disagreement before interpreting results'
    budgets=[];diagnostic_rows=0;maxmass=0.;recoveries=[]
    for f in sorted((OUT/'runs').glob('diagnostics_*.csv')):
        rows=read(f);diagnostic_rows+=len(rows)
        assert all(r['support_failure']=='false' or r.get('recovered')=='true' for r in rows)
        recoveries.extend(r for r in rows if r.get('recovered')=='true')
        assert all(float(r['root_terminal_mass'])==0 and float(r['terminal_mass'])==0 for r in rows)
        by=collections.defaultdict(list)
        for r in rows: by[r['policy']].append(r)
        for name, rs in by.items():
            budgets.append((name,len(rs),sum(int(r['rollout_starts']) for r in rs),sum(int(r['transition_evaluations']) for r in rs),sum(float(r['decision_s']) for r in rs),max(int(r['rollout_starts']) for r in rs)))
    by=collections.defaultdict(list)
    for row in budgets:by[row[0]].append(row)
    with (OUT/'budget_summary.csv').open('w') as f:
        w=csv.writer(f);w.writerow(['policy','decisions','actual_rollout_starts','transition_evaluations','decision_s','mean_rollouts','mean_transitions','mean_decision_s','max_rollouts'])
        for name,rs in sorted(by.items()):
            n=sum(r[1] for r in rs);roll=sum(r[2] for r in rs);trans=sum(r[3] for r in rs);sec=sum(r[4] for r in rs)
            w.writerow([name,n,roll,trans,sec,roll/n,trans/n,sec/n,max(r[5] for r in rs)])
    with (OUT/'recoveries.csv').open('w') as f:
        fields=['policy','seed_index','block','removed_terminal_mass','surviving_count','recovery_proposals','recovery_candidates','recovery_ess']
        w=csv.DictWriter(f,fieldnames=fields,extrasaction='ignore');w.writeheader();w.writerows(recoveries)
    manifest['diagnostics']={'recovered_depletion_events':len(recoveries),'affected_episodes':len({(r['policy'],r['seed_index']) for r in recoveries}),'decisions':diagnostic_rows,'max_live_root_terminal_mass':maxmass,'known_c_mismatches':0,'known_c_comparisons':400,'status':'validated'}
    manifest['result_sha256']={str(p.relative_to(OUT)):hashlib.sha256(p.read_bytes()).hexdigest() for sub in ['runs','known-c'] for p in (OUT/sub).glob('*.csv')}
    (OUT/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print('Complete suite: 3200 episodes, 200 known-C episodes, 400 oracle comparisons; all live roots valid; recovered depletion events recorded separately.')
if __name__=='__main__':main()
