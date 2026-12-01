"""Record exact analysis source, environment, raw inputs and generated artifacts."""
import argparse,hashlib,json,pathlib,shutil,subprocess,time
ROOT=pathlib.Path(__file__).resolve().parents[2]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    ap=argparse.ArgumentParser();ap.add_argument('domain',choices=['crack','warehouse']);ap.add_argument('runs');ap.add_argument('out');args=ap.parse_args()
    out=ROOT/args.out;runs=ROOT/args.runs
    analyzer=ROOT/('examples/crack_inspection/analyze.jl' if args.domain=='crack' else 'WareHouse/warehouse_robots/analyze.jl')
    files=[analyzer,ROOT/'paper/t1t2/seed_statistics.jl']
    for p in files:
        q=out/'analysis-source'/p.relative_to(ROOT);q.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(p,q)
    record={'generated_unix':time.time(),'git_head':subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip(),'analysis_source_sha256':{str(p.relative_to(ROOT)):sha(p) for p in files},'julia':'1.12.6','environment_sha256':{f:sha(ROOT/'WareHouse/warehouse_robots/env'/f) for f in ['Project.toml','Manifest.toml']},'bootstrap':{'resamples':20000,'rng':'Xoshiro(1)','unit':'whole environment seed, preserving policies and replicates'},'input_sha256':{str(p.relative_to(ROOT)):sha(p) for p in sorted(runs.glob('*.csv')) if p.name.startswith(('episodes_','status_','filter_','grid_','slowzone_grid_'))},'output_sha256':{p.name:sha(p) for p in sorted(out.iterdir()) if p.is_file() and p.suffix in ['.csv','.md','.png']}}
    if args.domain=='crack':record['primary_rule']='planner - ce-mean and planner - planner-olf-cm; mean > 0 and Holm-adjusted two-sided paired-t p < 0.05'
    temp=out/'analysis_manifest.tmp';temp.write_text(json.dumps(record,indent=2)+'\n');temp.replace(out/'analysis_manifest.json')
if __name__=='__main__':main()
