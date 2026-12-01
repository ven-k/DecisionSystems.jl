"""Resume interrupted warehouse chunks without changing policies or seed budgets.

Finished chunks (including recorded failures) are reused after status/outcome validation and source hash
checks. Interrupted chunks and logs are archived before exact reruns. The worker
limit can be changed between jobs via warehouse/worker_limit.txt (maximum 24).
"""
import concurrent.futures,csv,hashlib,json,pathlib,re,shutil,time
import run_warehouse_corrections as suite
OUT=suite.OUT;RUNS=OUT/'runs'
def atomic_json(path,data):
    temp=path.with_suffix('.tmp');temp.write_text(json.dumps(data,indent=2)+'\n');temp.replace(path)
def finished(stem):
    st=RUNS/f'status_{stem}.csv';ep=RUNS/f'episodes_{stem}.csv'
    if not(st.exists() and ep.exists()):return False
    statuses=suite.rows(st);episodes=suite.rows(ep)
    completed={r['seed_index'] for r in statuses if r['status']=='complete'}
    return len(statuses)==50 and len({r['seed_index'] for r in statuses})==50 and len(episodes)==len(completed) and completed=={r['seed_index'] for r in episodes}
def main(reason="worker session ended with SIGTERM (exit 143), cause unknown"):
    path=OUT/'manifest.json';m=json.loads(path.read_text())
    core=['model.jl','filter.jl','policies.jl','run.jl','pomcpow.jl','correction_suite.jl']
    if m.get('entrypoint')=='recovery_suite.jl':core+=['recovery.jl','recovery_suite.jl']
    for f in core:
        rel='WareHouse/warehouse_robots/'+f
        assert suite.sha(suite.ROOT/rel)==m['source_sha256'][rel],f'simulation source changed: {f}'
    for env in ['env','env-pomcpow']:
        for f in ['Project.toml','Manifest.toml']:
            rel=f'WareHouse/warehouse_robots/{env}/{f}';assert suite.sha(suite.ROOT/rel)==m['source_sha256'][rel]
    stamp=time.strftime('%Y%m%dT%H%M%SZ',time.gmtime());archive=OUT/f'interrupted-{stamp}'
    jobs=[];reused=[];interrupted=[]
    for first in [1,51,101,151]:
        for label in m['labels']:
            stem=f'{label}_{first}-{first+49}'
            if finished(stem):reused.append(stem);continue
            files=[RUNS/f'{prefix}_{stem}.{ext}' for prefix,ext in [('status','csv'),('episodes','csv'),('filter','csv'),('diagnostics','csv'),('runtime','txt')]]
            files += [RUNS/'logs'/f'{stem}.{ext}' for ext in ['log','json']]
            found=[f for f in files if f.exists()]
            if found:
                interrupted.append(stem)
                for f in found:
                    dest=archive/f.relative_to(RUNS);dest.parent.mkdir(parents=True,exist_ok=True);shutil.move(str(f),str(dest))
            match=re.search(r'(-r[23])$',label);suffix=match[1] if match else '';policy=label[:-len(suffix)] if suffix else label
            jobs.append((policy,label,suite.SALTS[suffix],first,first+49))
    m.setdefault('resumptions',[]).append({'time':stamp,'reason':reason,'reused_finished_chunks':reused,'archived_incomplete_chunks':interrupted,'archive':archive.name,'launcher_sha256':suite.sha(pathlib.Path(__file__).resolve())})
    m['status']='running';m['progress_complete_chunks']=len(reused);atomic_json(path,m)
    pending=iter(jobs);active={};results=[];exhausted=False
    with concurrent.futures.ThreadPoolExecutor(max_workers=24) as pool:
        while active or not exhausted:
            setting=(OUT/'worker_limit.txt').read_text().strip()
            if setting=='auto':
                crack=json.loads((OUT.parent/'crack/manifest.json').read_text())
                limit=24 if crack['status']=='complete' else 12
            else:limit=max(1,min(24,int(setting)))
            while len(active)<limit and not exhausted:
                try:job=next(pending)
                except StopIteration:exhausted=True;break
                active[pool.submit(suite.launch,job,m.get("entrypoint","correction_suite.jl"))]=job
            if not active:continue
            done,_=concurrent.futures.wait(active,timeout=2,return_when=concurrent.futures.FIRST_COMPLETED)
            for future in done:
                job=active.pop(future);result=future.result();results.append(result)
                m['progress_complete_chunks']=len(reused)+sum(r['exit_code']==0 for r in results)
                m['last_update_unix']=time.time();atomic_json(path,m)
    statuses=[r for f in RUNS.glob('status_*.csv') for r in suite.rows(f)]
    m['jobs']=[json.loads(f.read_text()) for f in sorted((RUNS/'logs').glob('*.json'))]
    m['completed_episodes']=sum(r['status']=='complete' for r in statuses)
    m['support_failures']=sum(r['status']=='support_failure' for r in statuses)
    m['numerical_errors']=sum(r['status']=='numerical_error' for r in statuses)
    m['elapsed_s']=time.time()-m['started_unix']
    m['status']='complete' if len(statuses)==6200 and m['completed_episodes']==6200 and all(r['exit_code']==0 for r in m['jobs']) else 'incomplete'
    atomic_json(path,m)
if __name__=='__main__':main()
