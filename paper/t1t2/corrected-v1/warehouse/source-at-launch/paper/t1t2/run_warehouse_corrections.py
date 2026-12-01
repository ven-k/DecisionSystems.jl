"""Rerun every historical warehouse belief-policy label after the invariant fix."""
import concurrent.futures,csv,hashlib,json,os,pathlib,re,shutil,subprocess,time
ROOT=pathlib.Path(__file__).resolve().parents[2];OUT=ROOT/'paper/t1t2/corrected-v1/warehouse'
SALTS={'':'0','-r2':'11400714819323198485','-r3':'13787848793156543929'}
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def rows(p):
    with p.open() as f:return list(csv.DictReader(f))
def launch(job,driver="correction_suite.jl"):
    policy,label,salt,first,last=job;out=OUT/'runs';stem=f'{label}_{first}-{last}'
    envdir=ROOT/'WareHouse/warehouse_robots'/('env-pomcpow' if policy.startswith('pomcpow') else 'env')
    env=os.environ|{'OUT':str(out),'POLICY':policy,'LABEL':label,'POLICY_SALT':salt,'FIRST':str(first),'LAST':str(last),'JULIA_NUM_THREADS':'1','JULIA_DEPOT_PATH':'/tmp/claims-fix-depot:/home/ven-k/.julia'}
    rec={'policy':policy,'label':label,'salt':salt,'first':first,'last':last,'environment':str(envdir.relative_to(ROOT)),'project_sha256':sha(envdir/'Project.toml'),'manifest_sha256':sha(envdir/'Manifest.toml'),'started_unix':time.time()}
    with (out/'logs'/f'{stem}.log').open('w') as log:
        r=subprocess.run(['julia','+1.12','--startup-file=no',f'--project={envdir}',str(ROOT/'WareHouse/warehouse_robots'/driver)],env=env,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT)
    rec|={'elapsed_s':time.time()-rec['started_unix'],'exit_code':r.returncode}
    (out/'logs'/f'{stem}.json').write_text(json.dumps(rec,indent=2)+'\n')
    print(label,first,last,r.returncode,round(rec['elapsed_s'],1),flush=True);return rec

def main():
    tests=(OUT/'validation/tests.log').read_text()
    assert 'Corrected warehouse replay' in tests and 'Error During Test' not in tests and 'Fail' not in tests
    runs=OUT/'runs';(runs/'logs').mkdir(parents=True,exist_ok=True)
    assert not list(runs.glob('episodes_planner*')),'refusing to overwrite corrected runs'
    original=ROOT/'paper/t1t2/runs';labels=set()
    for f in original.glob('episodes_*.csv'):labels.update(r['policy'] for r in rows(f))
    labels-= {'run-fast','slow-zone'};assert len(labels)==31
    paths=sorted([*ROOT.glob('WareHouse/warehouse_robots/*.jl'),ROOT/'paper/t1t2/seed_statistics.jl',pathlib.Path(__file__).resolve(),*[ROOT/f'WareHouse/warehouse_robots/{env}/{f}.toml' for env in ['env','env-pomcpow'] for f in ['Project','Manifest']]])
    hashes={str(p.relative_to(ROOT)):sha(p) for p in paths}
    for p in paths:
        dst=OUT/'source-at-launch'/p.relative_to(ROOT);dst.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(p,dst)
    assert sha(ROOT/'WareHouse/warehouse_robots/model.jl')==sha(OUT/'audit/source-baseline/model.jl')
    old=(OUT/'audit/source-baseline/policies.jl').read_text();new=(ROOT/'WareHouse/warehouse_robots/policies.jl').read_text()
    assert old.split('const PLANNER_VIEWS')[0]==new.split('const PLANNER_VIEWS')[0]
    reused={}
    for policy in ['run-fast','slow-zone']:
        for p in original.glob(f'episodes_{policy}_*.csv'):shutil.copyfile(p,runs/p.name);reused[str(p.relative_to(ROOT))]=sha(p)
    for p in original.glob('slowzone_grid_*.csv'):shutil.copyfile(p,runs/p.name);reused[str(p.relative_to(ROOT))]=sha(p)
    manifest={'baseline':subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip(),'corrected_code_revision':'uncommitted working-tree snapshot; source-at-launch contains exact files','source_sha256':hashes,'source_digest':hashlib.sha256(json.dumps(hashes,sort_keys=True).encode()).hexdigest(),'julia':'1.12.6','labels':sorted(labels),'salts':SALTS,'seed_indices':[1,200],'episodes':6200,'reused_inputs':reused,'reuse_check':'model and baseline policy definitions unchanged; terminal update skip does not alter actions/outcomes','analysis':'exploratory; whole-seed bootstrap 20000, Xoshiro(1), replicate-averaged outcomes; no pooled Fisher/McNemar','parameters':'unchanged historical search budgets: 60 particles, depth 2, n_obs 6, n_leaf 24 (OLF-cm 144), roll_h 20; original POMCPOW configurations','status':'running','started_unix':time.time()}
    path=OUT/'manifest.json';path.write_text(json.dumps(manifest,indent=2)+'\n')
    jobs=[]
    # Spread configurations across early jobs so support issues surface promptly.
    for first in [1,51,101,151]:
        for label in sorted(labels):
            match=re.search(r'(-r[23])$',label);suffix=match[1] if match else '';policy=label[:-len(suffix)] if suffix else label
            jobs.append((policy,label,SALTS[suffix],first,first+49))
    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool:results=list(pool.map(launch,jobs))
    status=[r for f in runs.glob('status_*.csv') for r in rows(f)]
    manifest|={'jobs':results,'elapsed_s':time.time()-manifest['started_unix'],'completed_episodes':sum(r['status']=='complete' for r in status),'support_failures':sum(r['status']=='support_failure' for r in status),'numerical_errors':sum(r['status']=='numerical_error' for r in status)}
    manifest['status']='complete' if len(status)==6200 and manifest['completed_episodes']==6200 and all(r['exit_code']==0 for r in results) else 'incomplete'
    path.write_text(json.dumps(manifest,indent=2)+'\n')
if __name__=='__main__':main()
