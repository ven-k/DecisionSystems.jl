"""Archive the incomplete mask-only attempt and restart all fixed comparisons."""
import hashlib,json,pathlib,shutil,subprocess,time
import run_warehouse_corrections as suite
import resume_warehouse_corrections as resume
ROOT=suite.ROOT;OUT=suite.OUT

def main():
    log=(OUT/'recovery-validation/tests.log').read_text()
    assert 'Unsupported payload-prior seed 30, replicate 3' in log and 'Fail' not in log and 'Error During Test' not in log
    old=json.loads((OUT/'manifest.json').read_text());assert old['status']=='incomplete'
    archive=OUT/'attempt-without-recovery';archive.mkdir(exist_ok=True)
    for name in ['runs','manifest.json','source-at-launch','suite.log','resume.log','ATTEMPT-WITHOUT-RECOVERY.md']:
        p=OUT/name
        if p.exists():shutil.move(str(p),str(archive/name))
    for p in OUT.glob('interrupted-*'):shutil.move(str(p),str(archive/p.name))
    paths=sorted([*ROOT.glob('WareHouse/warehouse_robots/*.jl'),ROOT/'paper/t1t2/seed_statistics.jl',pathlib.Path(__file__).resolve(),ROOT/'paper/t1t2/run_warehouse_corrections.py',ROOT/'paper/t1t2/resume_warehouse_corrections.py',*[ROOT/f'WareHouse/warehouse_robots/{env}/{f}.toml' for env in ['env','env-pomcpow'] for f in ['Project','Manifest']]])
    hashes={str(p.relative_to(ROOT)):suite.sha(p) for p in paths}
    for p in paths:
        q=OUT/'source-at-launch'/p.relative_to(ROOT);q.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(p,q)
    runs=OUT/'runs';(runs/'logs').mkdir(parents=True,exist_ok=True)
    for rel,digest in old['reused_inputs'].items():
        source=ROOT/rel;assert suite.sha(source)==digest;shutil.copyfile(source,runs/source.name)
    m={k:old[k] for k in ['baseline','julia','labels','salts','seed_indices','episodes','reused_inputs','reuse_check','analysis','parameters']}
    m.update({'corrected_code_revision':'uncommitted working-tree snapshot; exact source-at-launch files','source_sha256':hashes,'source_digest':hashlib.sha256(json.dumps(hashes,sort_keys=True).encode()).hexdigest(),'entrypoint':'recovery_suite.jl','recovery':{'method':'prior proposal, full-history survival rejection, complete sensor log likelihood, systematic resampling','surviving_candidates':512,'proposal_cap':100000,'limitation':'finite importance approximation; ESS can approach one and is always reported; no credible-interval calibration claimed'},'previous_attempt':'attempt-without-recovery/manifest.json','started_unix':time.time(),'status':'running'})
    resume.atomic_json(OUT/'manifest.json',m)
    (OUT/'worker_limit.txt').write_text('auto\n')
    resume.main(reason='fresh full-suite launch after validated full-history recovery; no belief outcomes reused')
if __name__=='__main__':main()
