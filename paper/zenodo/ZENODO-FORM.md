# Zenodo upload: Value of caution and inspection in belief-space planning

File: `paper/zenodo/caution-and-inspection.pdf` (12 pages, US letter, 399 KB,
SHA-256 `2807b165590af0796417c4fa693696224687d1bfb7117d9c3d78de4a1fc5969a`). Built from
`paper/caution-and-inspection.tex` on 2026-12-01. PDF metadata: Title, Author, Subject and Keywords are set; all 17 fonts
are embedded; no local paths are embedded; every link resolves to a DOI, arXiv, publisher or GitHub URL.
If the text changes, rebuild and upload that build:

```bash
cd paper && B=$(mktemp -d) && pdflatex -output-directory $B caution-and-inspection.tex && pdflatex -output-directory $B caution-and-inspection.tex \
  && cp $B/caution-and-inspection.pdf zenodo/
```

The code and data are not uploaded to Zenodo. The paper cites them as commit
`1ad762a9158cf89e5218a0fed04c2941f3b3843d` on branch `caution-and-inspection`, which is pushed. Never
delete or force-push that branch. If it is merged, use a merge commit so the cited commit stays on `main`.

## Before uploading

- [ ] Commit and push the source of this PDF. Since `1ad762a`, the source was renamed from `PAPER-A.tex` to
      `caution-and-inspection.tex`, its reproducibility link now points at the commit, and its PDF metadata
      gained Subject and Keywords.
- [ ] Decide on ORCID and funding (both blank below).

## Form fields

- **Do you already have a DOI?** No. Zenodo assigns one on publish.
- **Resource type:** Publication → Preprint
- **Title:** Value of caution and inspection in belief-space planning
- **Publication date:** the upload date
- **Creators:** Bhat, Venkateshprasad (Personal). ORCID: add yours if you have one. Affiliation: none,
  as in the paper.
- **Contributors:** none
- **Description:**

  Certainty equivalence (CE), planning on a point estimate of a hidden physical state, is the usual
  shortcut in online control under uncertainty. We measure what it costs, and where the loss comes
  from, on two simulated physical systems in which the episodes, the filter and the tree search all
  call the same ODE model through DecisionSystems.jl. Each comparison keeps one search and changes
  only its input: the full posterior, the posterior mean, or the posterior with future readings
  ignored (open-loop feedback, OLF). On 200 held-out fatigue-crack components, CE-mean let nearly
  every crack grow to rupture, and the full planner gained 16.79 [15.62, 17.96] discounted return
  units over it. OLF, which hedges over the posterior but never inspects, recovered 15.65 of those
  units. Anticipating inspection readings added 1.14 [0.64, 1.64], with 8 ruptures in 400 runs
  against OLF's 2. The same planner used 82% fewer inspections than a tuned periodic schedule. In
  exploratory runs at an occluded warehouse crossing, hedging over the hidden robot without
  anticipating lidar matched the planner's gain over CE. Anticipating the readings showed no
  resolved effect.

- **License:** Creative Commons Attribution 4.0 International (as for the DecisionSystems.jl paper)
- **Copyright:** leave blank
- **Keywords and subjects:** POMDP; certainty equivalence; belief-space planning; value of information;
  dual control; particle filter; inspection planning; ODE models; Julia; DecisionSystems.jl
- **Languages:** English
- **Dates:** none
- **Version:** v1
- **Publisher:** Zenodo
- **Related works:**

  | Relation | Identifier | Scheme | Resource type |
  |---|---|---|---|
  | Cites | 10.5281/zenodo.24698326 | DOI | Publication / Preprint |
  | Is supplemented by | https://github.com/ven-k/DecisionSystems.jl/tree/1ad762a9158cf89e5218a0fed04c2941f3b3843d | URL | Software |
  | References | https://github.com/ven-k/DecisionSystems.jl | URL | Software |

  If you later post to arXiv, add "Is identical to" with the arXiv identifier, so citations are not split.
- **Funding:** none (add a grant if one applies)
- **Alternate identifiers:** none
- **Communities:** none required
- **Visibility:** Public record, public files. Upload the PDF and mark it as the default preview.
- **References** (one per line):

  ```
  R. A. Howard. Information value theory. IEEE Transactions on Systems Science and Cybernetics, 2(1), 22–26, 1966. doi:10.1109/TSSC.1966.300074
  P. Paris and F. Erdogan. A critical analysis of crack propagation laws. Journal of Basic Engineering, 85, 528–533, 1963. doi:10.1115/1.3656900
  Y. Ma, S. Gowda, R. Anantharaman, C. Laughman, V. Shah and C. Rackauckas. ModelingToolkit: A composable graph transformation system for equation-based modeling. Preprint, 2021. arXiv:2103.05244
  V. Bhat. DecisionSystems.jl: Closing the loop between physics and decisions. Preprint, Zenodo, 2026. doi:10.5281/zenodo.24698326
  C. Rackauckas and Q. Nie. DifferentialEquations.jl: A performant and feature-rich ecosystem for solving differential equations in Julia. Journal of Open Research Software, 5(1), 15, 2017. doi:10.5334/jors.151
  M. J. Kochenderfer, T. A. Wheeler and K. H. Wray. Algorithms for Decision Making. MIT Press, 2022.
  M. L. Littman, A. R. Cassandra and L. P. Kaelbling. Learning policies for partially observable environments: Scaling up. Proceedings of the 12th International Conference on Machine Learning, 362–370, 1995. doi:10.1016/B978-1-55860-377-6.50052-9
  D. Straub. Value of information analysis with structural reliability methods. Structural Safety, 49, 75–85, 2014. doi:10.1016/j.strusafe.2013.08.006
  M. Egorov, Z. N. Sunberg, E. Balaban, T. A. Wheeler, J. K. Gupta and M. J. Kochenderfer. POMDPs.jl: A framework for sequential decision making under uncertainty. Journal of Machine Learning Research, 18, 2017. https://www.jmlr.org/papers/v18/16-300.html
  S. Holm. A simple sequentially rejective multiple test procedure. Scandinavian Journal of Statistics, 6(2), 65–70, 1979. https://www.jstor.org/stable/4615733
  Z. Sunberg and M. Kochenderfer. Online algorithms for POMDPs with continuous state, action, and observation spaces. ICAPS, 259–263, 2018. arXiv:1709.06196
  A. A. Feldbaum. Dual control theory. I. Avtomatika i Telemekhanika, 21(9), 1240–1249, 1960. https://www.mathnet.ru/eng/at12624
  Y. Bar-Shalom and E. Tse. Dual effect, certainty equivalence, and separation in stochastic control. IEEE Transactions on Automatic Control, 19, 494–500, 1974. doi:10.1109/TAC.1974.1100635
  D. P. Bertsekas. Dynamic Programming and Stochastic Control. Academic Press, 1976. https://web.mit.edu/dimitrib/www/Bertsekas_1976_dynamic-programming.pdf
  A. Mesbah. Stochastic model predictive control with active uncertainty learning: A survey on dual control. Annual Reviews in Control, 45, 107–117, 2018. doi:10.1016/j.arcontrol.2017.11.001
  L. Maynard-Zhang, S. Choi, Y. Sattar, Y. Jedra, S. Dean and M. Fazel. Performance gaps between open-loop, certainty-equivalent, and optimal control under action-dependent observations. Preprint, 2026. arXiv:2610.33412
  K. G. Papakonstantinou and M. Shinozuka. Planning structural inspection and maintenance policies via dynamic programming and Markov processes. Part I: Theory. Reliability Engineering & System Safety, 130, 202–213, 2014. doi:10.1016/j.ress.2014.04.005
  P. G. Morato, K. G. Papakonstantinou, C. P. Andriotis, J. S. Nielsen and P. Rigo. Optimal inspection and maintenance planning for deteriorating structural components through dynamic Bayesian networks and Markov decision processes. Structural Safety, 94, 102140, 2022. doi:10.1016/j.strusafe.2021.102140
  R. Platt Jr., R. Tedrake, L. P. Kaelbling and T. Lozano-Pérez. Belief space planning assuming maximum likelihood observations. Robotics: Science and Systems VI, 2010. https://www.roboticsproceedings.org/rss06/p37.html
  H. Kurniawati, D. Hsu and W. S. Lee. SARSOP: Efficient point-based POMDP planning by approximating optimally reachable belief spaces. Robotics: Science and Systems IV, 2008. https://rdl.cecs.anu.edu.au/papers/rss08_SARSOP.pdf
  D. Silver and J. Veness. Monte-Carlo planning in large POMDPs. Advances in Neural Information Processing Systems, 23, 2010. https://papers.neurips.cc/paper_files/paper/2010/file/edfbe1afcf9246bb0d40eb4d8027d90f-Paper.pdf
  N. Ye, A. Somani, D. Hsu and W. S. Lee. DESPOT: Online POMDP planning with regularization. Journal of Artificial Intelligence Research, 58, 231–266, 2017. arXiv:1609.03250
  S. Ross, J. Pineau, S. Paquet and B. Chaib-draa. Online planning algorithms for POMDPs. Journal of Artificial Intelligence Research, 32, 663–704, 2008. https://jair.org/index.php/jair/article/download/10559/25275
  ```
