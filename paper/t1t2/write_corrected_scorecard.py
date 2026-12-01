"""Build the combined claims scorecard only from complete, validated suites."""
import csv,json,pathlib
ROOT=pathlib.Path(__file__).resolve().parents[2];OUT=ROOT/'paper/t1t2/corrected-v1'
def read(p):
    with p.open() as f:return list(csv.DictReader(f))
def pairs(p):return {(r['a'],r['b']):r for r in read(p)}
def ci(r,mean='mean',lo='t_lo',hi='t_hi'):
    return f"{float(r[mean]):+.2f} [{float(r[lo]):+.2f}, {float(r[hi]):+.2f}]"
def risk(r):return ci(r,'risk_difference_pp','lo_pp','hi_pp')+' pp'
def resolved(r):
    return 'positive' if float(r['t_lo'])>0 else 'negative' if float(r['t_hi'])<0 else 'unresolved'
def counts(domain,base,event):
    rs=[r for p in (OUT/domain/'runs').glob('episodes_*.csv') for r in read(p) if r['policy'] in [base,base+'-r2',base+'-r3']]
    return f"{sum(int(r[event]) for r in rs)}/{len(rs)}"
def main():
    manifests={d:json.loads((OUT/d/'manifest.json').read_text()) for d in ['crack','warehouse']}
    for m in manifests.values():assert m['status']=='complete' and m['diagnostics']['status']=='validated'
    C=pairs(OUT/'crack/seed_averaged_returns.csv');W=pairs(OUT/'warehouse/seed_averaged_returns.csv')
    CS=pairs(OUT/'crack/seed_clustered_safety.csv');WS=pairs(OUT/'warehouse/seed_clustered_safety.csv')
    primary=read(OUT/'crack/primary_returns.csv')
    assert len(primary)==2
    for r in primary:assert (float(r['mean'])>0 and float(r['holm_p'])<.05)==(r['resolved']=='true')
    accuracy=next(r for r in read(OUT/'warehouse/payload_accuracy.csv') if r['time_s']=='last')
    lines=['# Corrected T1/T2 scorecard — 2026-11-19','',
      'Complete: **3,200 crack and 6,200 warehouse belief-policy episodes**, on the original 200 environment seeds and original salts. Another 200 known-C episodes are a correctness diagnostic. Incumbents retain their original in-sample settings. These are corrected development-benchmark results, not fresh confirmation.','',
      '| Claim | Corrected evidence | Interpretation |','|---|---|---|']
    lines.append(f"| H1: belief planning versus CE | Crack {ci(C['planner','ce-mean'])}; warehouse {ci(W['planner','ce-mean'])} | Report separately in each domain. Crack uses the declared Holm rule; warehouse is exploratory ({resolved(W['planner','ce-mean'])} contrast). |")
    lines.append(f"| H2: point-estimate robustness | Planner − CE-MAP: crack {ci(C['planner','ce-map'])}; warehouse {ci(W['planner','ce-map'])} | Report robustness to mean and KDE-mode point estimates; this does not rule out a role for multimodality. |")
    lines.append(f"| H3: observation branching | Planner − nominal-leaf-count OLF-cm: crack {ci(C['planner','planner-olf-cm'])}; warehouse {ci(W['planner','planner-olf-cm'])} | Scope to depth 2 with fully observed leaf rollouts. Warehouse contrast is {resolved(W['planner','planner-olf-cm'])}, not an equivalence result. Actions affect visibility through ego position. |")
    lines.append(f"| H4: root payload substitution | Planner − prior {ci(W['planner','payload-prior'])}; recentred − narrow {ci(W['payload-recentred','payload-narrow'])} | Exploratory input-substitution effects. Neither contrast measures a parameter-conditioned posterior or proves zero payload information value. |")
    lines.append(f"| H4: mover collapse | Planner − mover-collapse {ci(W['planner','mover-mean'])}; residual mover-collapse − CE {ci(W['mover-mean','ce-mean'])} | The collapse changes mover position, speed, controller state and command. No additive causal decomposition is inferred from overlapping intervals. |")
    lines.append(f"| H5: payload estimation | Last-step n={accuracy['n']}: SD median {float(accuracy['sd_median']):.2f} kg; absolute-error median {float(accuracy['error_median']):.2f} kg; within 3 kg {accuracy['within3']}/{accuracy['n']}, within 5 kg {accuracy['within5']}/{accuracy['n']} | Without a direct payload sensor. Spread, error and empirical tolerance coverage are separate; no calibrated credible intervals are claimed. |")
    lines.append(f"| H6: incumbent comparison | Return: crack {ci(C['planner','periodic'])}; warehouse {ci(W['planner','slow-zone'])}. Risk difference: crack {risk(CS['planner','periodic'])}; warehouse {risk(WS['planner','slow-zone'])} | Exploratory return and safety comparisons under the specified rewards; incumbents were tuned in-sample. |")
    lines.append(f"| H7: named solvers | Planner minus POMCPOW {ci(W['planner','pomcpow'])}; planner minus POMCPOW-h {ci(W['planner','pomcpow-h'])} | Respectively {resolved(W['planner','pomcpow'])} and {resolved(W['planner','pomcpow-h'])} exploratory contrasts at these configurations. No optimality or equivalence claim. |")
    lines.append('| H8: second domain | Each domain has its own return and safety tables. | Do not rank CE failure severity by differences across reward scales, discounts and horizons. |')
    lines += ['', '## Predeclared crack primary family','', '| Contrast | Ordinary 95% paired-t CI | Holm-adjusted two-sided p | Positive advantage resolved |','|---|---|---|---|']
    for r in primary:lines.append(f"| {r['a']} − {r['b']} | {ci(r,'mean','lo','hi')} | {float(r['holm_p']):.6g} | {'yes' if r['resolved']=='true' else 'no'} |")
    lines += ['', 'The rule requires **positive mean and Holm-adjusted two-sided p < 0.05** across these two comparisons. All other contrasts are exploratory. Return and binary safety outcomes are averaged within seed before differencing; the safety bootstrap resamples whole seeds, retaining all policies and replicates (20,000 resamples, Xoshiro(1)). Per-replicate exact rate intervals and McNemar tests are secondary. The bootstrap cannot bound unseen risk for an arm with zero observed events, and a null comparison does not establish equal safety.','',
      f"Descriptive failure counts over 200 unique components per domain: crack planner {counts('crack','planner','ruptured')} versus periodic {counts('crack','periodic','ruptured')}; warehouse planner {counts('warehouse','planner','collided')} versus slow-zone {counts('warehouse','slow-zone','collided')}. Repeated components are not independent arms.",'',
      'Known-C reproduces both state-oracle replicates exactly in all 400 comparisons. It uses only C at initialization, known A0 and its action history; action-value checks also cover operation and repair. The root C substitutions are different, deliberately limited input variants. An informed approximate planner is not an optimal-performance bound.','',
      '`G = P + C` is an arithmetic identity among the tested policies, not a unique decomposition of optimal value into caution and probing. Nominal leaf counts do not imply equal time or estimator variance. The historical “388 per arm” was an unpaired normal approximation, not a power guarantee for this repeated-seed design.','', '## Filter and provenance checks','']
    for domain,m in manifests.items():
        d=m['diagnostics'];lines.append(f"- {domain}: {m['completed_episodes']} completed belief episodes; {d['decisions']} live roots checked; zero remaining terminal probability; {d['recovered_depletion_events']} explicitly recovered depletion events in {d['affected_episodes']} episodes; zero unrecovered support or numerical failures. Exact source snapshots, baseline b84f80a, environments and per-job hashes are in [{domain}/manifest.json]({domain}/manifest.json).")
    lines += ['', 'History recovery replays prior proposals through all executed actions, rejects the first contradiction of observed survival and weights all sensor readings in log space. It does not receive hidden current state. Finite importance sampling can have ESS near one; every recovery records its ESS and proposal count. The incomplete attempts are preserved separately and contribute no selected outcomes to the final comparison.','',
      'Evidence: [crack results](crack/RESULTS.md), [warehouse results](warehouse/RESULTS.md), [crack safety](crack/seed_clustered_safety.csv), [warehouse safety](warehouse/seed_clustered_safety.csv), [warehouse accuracy](warehouse/payload_accuracy.csv), [crack budget check](crack/TIMING.md). Historical raw CSVs and generated results remain unchanged outside corrected-v1.']
    (OUT/'SCORECARD.md').write_text('\n'.join(lines)+'\n')
    summary=(f"Corrected warehouse results (6,200 episodes, original seeds/salts; exploratory): planner − CE-mean {ci(W['planner','ce-mean'])}; planner − CE-MAP {ci(W['planner','ce-map'])}; planner − OLF-cm {ci(W['planner','planner-olf-cm'])}. "
      f"Against the tuned incumbent, return difference is {ci(W['planner','slow-zone'])} and seed-clustered collision-risk difference is {risk(WS['planner','slow-zone'])}. "
      f"Planner minus POMCPOW is {ci(W['planner','pomcpow'])}; the contrast is {resolved(W['planner','pomcpow'])}, not an equivalence claim. "
      f"Last-step payload SD median is {float(accuracy['sd_median']):.2f} kg, absolute-error median {float(accuracy['error_median']):.2f} kg; {accuracy['within3']}/{accuracy['n']} errors are within 3 kg and {accuracy['within5']}/{accuracy['n']} within 5 kg. "
      'Root parameter substitutions remain distinct from conditional information oracles. Recovery and low-ESS limitations are documented in the corrected scorecard.')
    print(summary)
if __name__=='__main__':main()
