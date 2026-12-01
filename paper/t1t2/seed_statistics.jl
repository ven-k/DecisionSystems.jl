# Shared paired analysis. POMDPTools already depends on Distributions in both
# pinned experiment environments; use that module without changing their hashes.
import POMDPTools.POMDPDistributions: Distributions
const ANALYSIS_SEED = 1
const BOOTSTRAP_B = 20_000
# Declared seed-index range. Defaults reproduce the development-seed analysis
# (1:200); the fresh confirmation batch sets FRESH_SEEDS=1 and its own range.
const EXPECTED_SEEDS = parse(Int,get(ENV,"SEED_FIRST","1")):parse(Int,get(ENV,"SEED_LAST","200"))
const FRESH_SEEDS = get(ENV,"FRESH_SEEDS","0") == "1"

function paired_pvalue(x)
  n=length(x); n>1 || error("need at least two independent seeds")
  se=std(x)/sqrt(n); m=mean(x)
  se==0 && return m==0 ? 1.0 : 0.0
  return 2Distributions.ccdf(Distributions.TDist(n-1),abs(m/se))
end
function holm_adjust(ps)
  order=sortperm(ps); adjusted=similar(ps,Float64); running=0.0
  for (rank,i) in enumerate(order)
    running=max(running,min(1.0,(length(ps)-rank+1)*ps[i]))
    adjusted[i]=running
  end
  adjusted
end

function seed_contrast(RA,RB,field)
  n=length(first(RA))
  all(length(r)==n for r in vcat(RA,RB)) || error("unbalanced seed sets")
  [mean(getproperty(r[i],field) for r in RA)-mean(getproperty(r[i],field) for r in RB) for i in 1:n]
end

function clustered_safety(io,eps,pairs,event; out=OUT)
  println(io,"\n## Safety differences: seeds are the independent units\n")
  println(io,"Within each seed, average each policy's binary outcomes over replicates, then subtract. ",
    "Bootstrap whole seed records (20,000 percentile resamples; Xoshiro seed 1). ",
    "The same resampled seed indices apply to all policies and replicates. ",
    "Counts pooled over repeats are descriptive only. Per-replicate exact rate intervals and McNemar tests remain secondary. ",
    "A zero-event arm stays zero in every bootstrap sample, so this bootstrap cannot bound its unseen risk; retain its per-replicate exact rate interval. A constant-difference bootstrap and a null result do not establish equal safety.\n")
  println(io,"| A − B | unique seeds | runs A / B | risk difference pp [bootstrap 95% CI] | boundary note |")
  println(io,"|---|---|---|---|---|")
  rows=NamedTuple[]
  for (a,b,_) in pairs
    RA=runs_of(eps,a); RB=runs_of(eps,b)
    (isempty(RA)||isempty(RB)) && continue
    d=100 .* seed_contrast(RA,RB,event); lo,hi=boot_ci(d;B=BOOTSTRAP_B,rng=Xoshiro(ANALYSIS_SEED))
    zero_a=all(!getproperty(e,event) for r in RA for e in r)
    zero_b=all(!getproperty(e,event) for r in RB for e in r)
    note=zero_a && zero_b ? "all-zero events; no useful upper risk bound" :
         zero_a ? "A has zero events; bootstrap cannot bound its unseen risk" :
         zero_b ? "B has zero events; bootstrap cannot bound its unseen risk" :
         all(==(first(d)),d) ? "degenerate bootstrap; no equivalence inference" : ""
    @printf(io,"| %s − %s | %d | %d / %d | %+.3f [%+.3f, %+.3f] | %s |\n",a,b,length(d),length(RA),length(RB),mean(d),lo,hi,note)
    push!(rows,(a=a,b=b,n_seeds=length(d),runs_a=length(RA),runs_b=length(RB),risk_difference_pp=mean(d),lo_pp=lo,hi_pp=hi,boundary=note))
  end
  open(joinpath(out,"seed_clustered_safety.csv"),"w") do f
    isempty(rows) && return
    println(f,join(keys(first(rows)),','))
    for r in rows; println(f,join(values(r),',')); end
  end
end

function primary_returns(io,eps; out=OUT)
  pairs=[("planner","ce-mean"),("planner","planner-olf-cm")]
  ds=[seed_contrast(runs_of(eps,a),runs_of(eps,b),:ret) for (a,b) in pairs]
  ps=paired_pvalue.(ds); adjusted=holm_adjust(ps)
  println(io,"\n## Predeclared primary family (two return comparisons)\n")
  println(io,"An advantage is resolved only with positive mean and Holm-adjusted two-sided paired-t p < 0.05. ",
    "Ordinary 95% intervals are unadjusted. ",
    FRESH_SEEDS ? "This batch uses previously unused seed indices $(first(EXPECTED_SEEDS))–$(last(EXPECTED_SEEDS)), with code and analysis frozen before launch.\n" :
                  "This correction suite reuses development seeds; it is not fresh confirmation.\n")
  println(io,"| A − B | mean [ordinary 95% t-CI] | two-sided p | Holm p | advantage resolved |")
  println(io,"|---|---|---|---|---|")
  rows=NamedTuple[]
  for (j,(a,b)) in enumerate(pairs)
    m,lo,hi=mean_ci(ds[j]); resolved=m>0 && adjusted[j]<.05
    @printf(io,"| %s − %s | %s | %.8g | %.8g | %s |\n",a,b,fmt_ci(m,lo,hi),ps[j],adjusted[j],resolved ? "yes" : "no")
    push!(rows,(a=a,b=b,n_seeds=length(ds[j]),mean=m,lo=lo,hi=hi,p=ps[j],holm_p=adjusted[j],resolved=resolved))
  end
  open(joinpath(out,"primary_returns.csv"),"w") do f
    println(f,join(keys(first(rows)),',')); for r in rows; println(f,join(values(r),',')); end
  end
end

function validate_status_labels(eps,dir,labels)
  expected=collect(EXPECTED_SEEDS)
  for label in labels
    haskey(eps,label) || error("incomplete suite: missing $label")
    [e.seed_index for e in eps[label]]==expected || error("incomplete seeds for $label")
    all(e->isfinite(e.ret),eps[label]) || error("nonfinite outcome for $label")
    files=filter(f->startswith(f,"status_"*label*"_")&&endswith(f,".csv"),readdir(dir))
    isempty(files) && error("missing statuses for $label")
    status=vcat([read_csv(joinpath(dir,f)) for f in files]...)
    sort(parse.(Int,getproperty.(status,:seed_index)))==expected || error("incomplete/duplicate statuses for $label")
    all(r->r.status=="complete",status) || error("incomplete suite: support/numerical failure in $label")
  end
end
validate_correction_suite(eps,dir,views)=validate_status_labels(eps,dir,[p*s for p in views for s in ("","-r2")])

function write_seed_returns(eps,pairs;out=OUT)
  open(joinpath(out,"seed_averaged_returns.csv"),"w") do io
    println(io,"a,b,n_seeds,mean,t_lo,t_hi,boot_lo,boot_hi,unadjusted_exploratory_p")
    for (a,b,_) in pairs
      RA=runs_of(eps,a);RB=runs_of(eps,b)
      (isempty(RA)||isempty(RB)) && continue
      d=seed_contrast(RA,RB,:ret);m,lo,hi=mean_ci(d);bl,bh=boot_ci(d)
      println(io,join((a,b,length(d),m,lo,hi,bl,bh,paired_pvalue(d)),','))
    end
  end
end
