"""Build the manuscript's two vector figures with Python 3 and gnuplot 5+."""
import csv
import subprocess
from pathlib import Path

PAPER = Path(__file__).resolve().parents[1]
PAIRS = [
    ("planner", "periodic"), ("planner", "ce-mean"),
    ("planner-olf-cm", "ce-mean"), ("planner", "planner-olf-cm"),
]


def estimates(label, source, offset, pairs):
    path = PAPER / "t1t2" / source / "seed_averaged_returns.csv"
    with path.open() as stream:
        rows = {(r["a"], r["b"]): r for r in csv.DictReader(stream)}
    data = []
    for index, pair in enumerate(pairs):
        row = rows[pair]
        data.append(f"{row['mean']} {4-index+offset} {row['t_lo']} {row['t_hi']}")
    return f"${label} << EOD\n" + "\n".join(data) + "\nEOD\n"


def render(name, commands, size):
    script = f"""set term pdfcairo color size {size} font 'Liberation Sans,11'
set output 'figures/{name}.pdf'
set border 3
set tics nomirror out
set grid xtics lc rgb '#dddddd'
""" + commands
    subprocess.run(["gnuplot"], cwd=PAPER, input=script, text=True, check=True)


forest = estimates("dev", "crack-history-v1/exploratory", 0.11, PAIRS)
forest += estimates("fresh", "crack-history-v1/holdout", -0.11, PAIRS)
warehouse_pairs = [("planner", "slow-zone"), *PAIRS[1:]]
forest += estimates("warehouse", "corrected-v1/warehouse", 0, warehouse_pairs)
render("paired-return", forest + """
set multiplot layout 1,2 margins 0.196,0.946,0.25,0.86 spacing 0.07,0.0
set yrange [0.45:4.55]
set ytics scale 1.5 ('Planner − tuned rule' 4,'Planner − mean' 3,'OLF − mean' 2,'Planner − OLF' 1)
set xlabel 'Difference in crack return'
set xrange [-1:19]
set xtics 0,4,16
set title 'Crack inspection'
set key bottom right samplen 1
set xzeroaxis lt 1 lc rgb '#777777'
plot $dev using 1:2:3:4 with xerrorbars lw 1.4 pt 6 lc rgb '#33465a' title 'Exploratory', \
     $fresh using 1:2:3:4 with xerrorbars lw 1.4 pt 7 lc rgb '#087c70' title 'Holdout'
set ytics ('' 4,'' 3,'' 2,'' 1)
set xrange [-1.3:6.4]
set xtics -1,1,6
set xlabel 'Difference in warehouse return'
set title 'Warehouse crossing'
plot $warehouse using 1:2:3:4 with xerrorbars lw 1.4 pt 6 lc rgb '#33465a' title 'Development'
unset multiplot
""", "7.3in,2.9in")

render("inspection-band", """
gamma=0.95
cost=0.30
low=cost/(29*gamma)
high=1-cost/gamma
known(q)=1+gamma*(1-q)
hedge(q)=1+gamma*((1-30*q)>0 ? 1-30*q : 0)
inspect(q)=known(q)-cost
plan(q)=maxval(inspect(q),hedge(q))
maxval(a,b)=(a>b ? a : b)
set samples 1201
set xrange [0:1]
set xtics 0,0.25,1
set xlabel 'Prior probability of fast growth'
set object 1 rectangle from first low, graph 0 to first high, graph 1 behind fc rgb '#e1f1ee' fs solid noborder
set multiplot layout 1,2 margins 0.09,0.98,0.23,0.86 spacing 0.12,0
set title 'Two-block expected return'
set ylabel 'Discounted return'
set yrange [-28:3]
set key bottom left samplen 1
plot (x<1 ? 1+gamma*(1-30*x) : 1/0) lw 2 lc rgb '#a24a37' title 'Mean-rate CE', \
     hedge(x) dt 2 lw 2 lc rgb '#444444' title 'OLF', \
     plan(x) lw 2 lc rgb '#087c70' title 'Planner', \
     known(x) dt 3 lw 2 lc rgb '#4e5e93' title 'Known rate', \
     '+' using (1):(1) every ::0::0 with points pt 7 lc rgb '#a24a37' notitle
set title 'Value of anticipating the reading'
set ylabel 'Planner minus OLF'
set yrange [0:0.68]
unset key
plot plan(x)-hedge(x) lw 2.5 lc rgb '#087c70'
unset multiplot
""", "7.3in,2.85in")
