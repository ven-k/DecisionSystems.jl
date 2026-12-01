"""Verify the complete warehouse suite, including shared-filter provenance."""
import csv,collections,hashlib,json,pathlib
ROOT=pathlib.Path(__file__).resolve().parents[2];OUT=ROOT/'paper/t1t2/corrected-v1/warehouse'
def read(p):
    with p.open() as f:return list(csv.DictReader(f))
def main():
    m=json.loads((OUT/'manifest.json').read_text());assert m['status']=='complete','incomplete declared suite'
    statuses=[r for p in (OUT/'runs').glob('status_*.csv') for r in read(p)]
    assert len(statuses)==6200 and all(r['status']=='complete' for r in statuses)
    by=collections.defaultdict(list)
    for r in statuses:by[r['policy']].append(int(r['seed_index']))
    assert set(by)==set(m['labels'])
    assert all(sorted(v)==list(range(1,201)) for v in by.values())
    events=[];decisions=0
    for p in (OUT/'runs').glob('diagnostics_*.csv'):
        for r in read(p):
            assert None not in r,(p,r)
            decisions+=1
            assert float(r['root_terminal_mass'])==0
            if r['terminal_mass']:assert float(r['terminal_mass'])==0
            if r['revived_trajectories']:assert int(r['revived_trajectories'])==0
            assert r['support_failure']=='false' or r['recovered']=='true'
            if r['recovered']=='true':events.append(r)
    fields=['policy','seed_index','block','removed_terminal_mass','surviving_count','recovery_proposals','recovery_candidates','recovery_ess','recovery_rejected_trajectories']
    with (OUT/'recoveries.csv').open('w') as f:
        w=csv.DictWriter(f,fieldnames=fields,extrasaction='ignore');w.writeheader();w.writerows(events)
    old={};new={}
    for directory,lookup in [(OUT/'attempt-without-recovery/runs',old),(OUT/'runs',new)]:
        for p in directory.glob('episodes_*.csv'):
            for r in read(p):
                key=(r['policy'],r['seed_index']);assert key not in lookup;lookup[key]=r
    checked=0
    for key,r in old.items():
        if key[0] in ['run-fast','slow-zone']:continue
        assert all(r[k]==new[key][k] for k in ['ret','actions','collided','reached','n_stop','blocks','mp','sm0','vc0']),key
        checked+=1
    m['diagnostics']={'decisions':decisions,'max_live_root_terminal_mass':0,'revived_trajectories':0,'recovered_depletion_events':len(events),'affected_episodes':len({(r['policy'],r['seed_index']) for r in events}),'min_recovery_ess':min((float(r['recovery_ess']) for r in events),default=None),'unchanged_complete_mask_only_episodes':checked,'status':'validated'}
    m['result_sha256']={str(p.relative_to(OUT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in (OUT/'runs').glob('*.csv')}
    tmp=OUT/'manifest.tmp';tmp.write_text(json.dumps(m,indent=2)+'\n');tmp.replace(OUT/'manifest.json')
    print(json.dumps(m['diagnostics'],indent=2))
if __name__=='__main__':main()
