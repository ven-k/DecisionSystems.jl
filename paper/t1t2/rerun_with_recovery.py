"""Rerun the fixed crack suite after validating full-history support recovery.

Run from the repository root. Inputs and outputs are hashed; historical runs
are never overwritten. Re-running completed chunks requires a new output tree.
"""
import concurrent.futures, csv, hashlib, json, os, pathlib, shutil, subprocess, time
ROOT=pathlib.Path(__file__).resolve().parents[2]
OUT=ROOT/'paper/t1t2/corrected-v1'
POLICIES=['planner','planner-olf','ce-mean','ce-map','prior-c','oracle-c','oracle-state','planner-olf-cm']
SALTS=['0','11400714819323198485']
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def rows(p):
    with p.open() as f: return list(csv.DictReader(f))
def snapshot(destination):
    paths=sorted([*ROOT.glob('examples/crack_inspection/*.jl'),ROOT/'paper/t1t2/seed_statistics.jl',pathlib.Path(__file__).resolve(),ROOT/'WareHouse/warehouse_robots/env/Project.toml',ROOT/'WareHouse/warehouse_robots/env/Manifest.toml'])
    hashes={str(p.relative_to(ROOT)):sha(p) for p in paths}
    destination.mkdir(parents=True,exist_ok=True)
    for p in paths:
        q=destination/p.relative_to(ROOT);q.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(p,q)
    return hashes

def launch(job):
    policy,label,salt,first,last,out=job
    env=os.environ|{'OUT':str(out),'POLICY':policy,'LABEL':label,'POLICY_SALT':salt,'FIRST':str(first),'LAST':str(last),'JULIA_NUM_THREADS':'1','JULIA_DEPOT_PATH':'/tmp/claims-fix-depot:/home/ven-k/.julia'}
    envdir=ROOT/'WareHouse/warehouse_robots/env'
    record={'policy':policy,'label':label,'salt':salt,'first':first,'last':last,'started_unix':time.time(),'project_sha256':sha(envdir/'Project.toml'),'manifest_sha256':sha(envdir/'Manifest.toml')}
    stem=f'{label}_{first}-{last}'
    (out/'logs').mkdir(parents=True,exist_ok=True)
    with (out/'logs'/f'{stem}.log').open('w') as log:
        run=subprocess.run(['julia','+1.12','--startup-file=no',f'--project={envdir}',str(ROOT/'examples/crack_inspection/recovery_suite.jl')],env=env,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT)
    record|={'exit_code':run.returncode,'elapsed_s':time.time()-record['started_unix']}
    (out/'logs'/f'{stem}.json').write_text(json.dumps(record,indent=2)+'\n')
    print(label,first,last,run.returncode,round(record['elapsed_s'],1),flush=True)
    return record

def main():
    pre=rows(OUT/'crack/preflight-recovery/status_planner-olf_1-200.csv')
    assert [int(r['seed_index']) for r in pre]==list(range(1,201))
    assert all(r['status']=='complete' for r in pre),'preflight has support/numerical failures; validate recovery and rerun first'
    for log,expected in [('tests.log','Corrected deterministic replay'),('statistics.log','Paired seed statistics')]:
        s=(OUT/'crack/validation'/log).read_text();assert expected in s and 'Error During Test' not in s and 'Fail' not in s
    recovery_tests=(OUT/'crack/recovery-validation/tests.log').read_text()
    assert 'Previously unsupported episodes are replayable' in recovery_tests and 'Fail' not in recovery_tests and 'Error During Test' not in recovery_tests
    old_manifest=json.loads((OUT/'crack/manifest.json').read_text())
    assert old_manifest['status']=='incomplete' and old_manifest['support_failures']>0,'wait for the complete first attempt to be recorded'
    archive=OUT/'crack/attempt-without-recovery';archive.mkdir(exist_ok=True)
    for name in ['runs','known-c','manifest.json','source-at-launch','suite.log']:
        shutil.move(str(OUT/'crack'/name),str(archive/name))
    hashes=snapshot(OUT/'crack/source-at-launch')
    runs=OUT/'crack/runs';runs.mkdir(exist_ok=True)
    assert not list(runs.glob('episodes_planner*')),'refusing to overwrite corrected runs'
    # Environment/reward/observations/termination are in model.jl, unchanged.
    assert sha(ROOT/'examples/crack_inspection/model.jl')==sha(OUT/'source-baseline/model.jl')
    old=(OUT/'source-baseline/policies.jl').read_text();new=(ROOT/'examples/crack_inspection/policies.jl').read_text()
    assert old.split('# --- Belief-space planner')[0]==new.split('# --- Belief-space planner')[0]
    reused={}
    for p in ['periodic','always-inspect','run-to-failure']:
        source=ROOT/f'paper/t1t2/crack/runs/episodes_{p}_1-200.csv'
        if source.exists(): shutil.copyfile(source,runs/source.name);reused[str(source.relative_to(ROOT))]=sha(source)
    manifest={'baseline':subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip(),'corrected_code_revision':'uncommitted working-tree snapshot; exact files in source-at-launch','source_sha256':hashes,'source_digest':hashlib.sha256(json.dumps(hashes,sort_keys=True).encode()).hexdigest(),'julia':subprocess.check_output(['julia','+1.12','--startup-file=no','--version'],text=True).strip(),'seeds':[1,200],'salts':SALTS,'policies':POLICIES,'episodes':3200,'known_c_diagnostic_episodes':200,'primary_family':['planner - ce-mean','planner - planner-olf-cm'],'primary_rule':'mean > 0 and Holm adjusted two-sided paired-t p < 0.05','bootstrap':{'resamples':20000,'rng':'Xoshiro(1)'},'reused_inputs':reused,'baseline_reuse_check':'model.jl and incumbent policy methods unchanged; skipping terminal belief updates cannot change their actions or outcomes','parameters':{'n_particles':50,'depth':2,'n_obs':4,'n_leaf':8,'olf_cm_n_leaf':72,'roll_h':20,'roll_theta':.015,'periodic':[2,.004],'always_inspect':.010},'preflight_status_sha256':sha(OUT/'crack/preflight-recovery/status_planner-olf_1-200.csv'),'started_unix':time.time(),'status':'running','recovery':{'method':'prior proposal; full history survival rejection; all sensor log likelihoods; systematic resample','surviving_candidates':512,'proposal_cap':100000,'every_belief_variant':True},'previous_attempt':'attempt-without-recovery/manifest.json'}
    path=OUT/'crack/manifest.json';path.write_text(json.dumps(manifest,indent=2)+'\n')
    jobs=[(p,p+('' if rep==0 else '-r2'),salt,first,first+49,runs) for rep,salt in enumerate(SALTS) for p in POLICIES for first in [1,51,101,151]]
    known=OUT/'crack/known-c';known.mkdir(exist_ok=True)
    jobs += [('known-c','known-c','0',first,first+49,known) for first in [1,51,101,151]]
    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool: results=list(pool.map(launch,jobs))
    manifest['jobs']=results;manifest['elapsed_s']=time.time()-manifest['started_unix']
    statuses=[r for f in runs.glob('status_*.csv') for r in rows(f)]
    manifest['completed_episodes']=sum(r['status']=='complete' for r in statuses)
    manifest['support_failures']=sum(r['status']=='support_failure' for r in statuses)
    manifest['numerical_errors']=sum(r['status']=='numerical_error' for r in statuses)
    manifest['status']='complete' if len(statuses)==3200 and manifest['completed_episodes']==3200 and all(r['exit_code']==0 for r in results) else 'incomplete'
    path.write_text(json.dumps(manifest,indent=2)+'\n')
if __name__=='__main__': main()
