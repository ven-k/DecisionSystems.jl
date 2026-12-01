# Crack planner audit

This audit uses the crack planner from the fresh-seed source snapshot. It examines rupture recording, the runtime filter, and the two-block search separately. The original experiments and manuscript have been preserved. The original crack estimates need revalidation before release.

**Result.** Fixing the rupture callback and allowing each policy to choose its actions again yielded a mean return of 15.93 for the original planner (34/400 ruptures) versus 15.98 for the periodic rule (6/200). Changing the full planner's estimator to condition on the entire observation history increased its return to 17.18 and reduced ruptures to 11/400. Against periodic maintenance its paired return gain was +1.21 [0.50, 1.92]; the rupture-risk difference was −0.25 percentage points [−3.25, 2.50]. The grid estimator is an exploratory alternative chosen after inspecting these components. Confirm it on unused seeds before making a scientific superiority claim. The new runs did not re-tune the periodic rule.

## The rupture callback and the recorded episode disagree

The simulator stops an ODE solve on the upward crossing of 0.05 m. The archived callback only terminates integration. Both the reward and the environment's terminal predicate separately compare the returned floating-point length with 0.05 using an exact inequality. The event finder can stop a few floating-point units below the threshold. In that case the model charges no rupture penalty and offers another decision. A subsequent repair can keep the episode running for many blocks.

The event replay matched the recorded discounted return and the terminal classification at every block on 1,600 archived runs in each of the development and fresh cohorts. The fresh replay found:

| Controller | Runs | Archived ruptures | Episodes reaching a solver rupture event | Mean return after truncating the archived actions at the first event |
|---|---:|---:|---:|---:|
| Full planner | 400 | 26 | 40 | 15.843 |
| Periodic | 200 | 2 | 6 | 15.977 |
| Known growth rate | 200 | 0 | 62 | 12.141 |
| CE-mean | 400 | 388 | 388 | 1.653 |
| Matched OLF | 400 | 20 | 24 | 15.349 |

On planner seed index 212, first replicate, the solver returned 0.049999999999999996 m after 5,314 of the 10,000 cycles in the block. Its return code was Terminated. The episode recorded survival, then the controller repaired. Seed index 342, first replicate, crossed at block 6 and was finally recorded as a rupture at block 19. A state oracle and known-C controller can agree even when both use the same faulty terminal signal. Likewise the earlier audit of zero terminal mass checked the model's own predicate.

Truncating archived actions gives a direct accounting diagnostic. Changing terminal handling also changes simulated futures inside the search and therefore can change decisions before the first physical event. The closed-loop comparison below allows replanning. The bug occurs in the crack example, independently of the warehouse model.

## Belief estimates and search

Across the 29,614 fresh planner decisions up to and including the first solver event, the archived filter's one-block risk estimates for the action actually taken summed to 1.62. There were 40 solver-event ruptures. The filter assigned zero probability to 39 of those 40 decisions, and assigned 0.39% to the other. A sum of forecasts is a descriptive expected count on the visited decisions. It does not imply independent decisions or isolate a single cause.

Separately, we reproduced every action, total return and fatal action ranking of the 26 *originally recorded* failures. The true crack was longer than every positively weighted particle at all 26 final decision roots. On those same beliefs we recomputed the two-block action values using all particles for deterministic leaf values and 8,192 predictive inspection readings for the first decision. This more precise evaluation recommended running 21 times and inspecting five times. Neither action physically prevents rupture in that block. This test isolates action-value sampling at the recorded roots. Some recorded final roots already follow an unnoticed physical rupture, and this test cannot measure the benefit of a deeper or differently designed policy earlier in the episode.

An offline filter diagnostic integrated the same recorded histories on grids of 16,384 and 32,768 prior quantiles of the fixed rate. Each grid used the archived environment dynamics, readings and survival convention and supplied 50 posterior quantiles to the same reference search. Each selected repair on 18 of the 26 recorded final roots (17 agreed cases). The grid risk varied between resolutions. The grids are numerical estimates. The prospective controller comparison on the corrected model is the test of the practical effect.

The archived search uses a two-block tree and a 20-block continuation rule that can see the true simulated crack. It has no remaining-mission argument. For example, it bought 11 inspections on the final block across the 400 original fresh runs, although running has the identical physical transition and saves 0.30 when no decision remains. The particle filter starts with 50 random growth rates, perturbs a physically constant rate each block, and resamples. Its recovery trigger handles total loss of support; a live but overconfident belief can pass that check.

## Closed-loop diagnostic

The [plan](CLOSED-LOOP-PLAN.txt) fixes all three arms before examining new outcomes. All use the same simulator change: the callback writes the exact absorbing crack length and then terminates. During construction of the history grid, the callback status was asserted to agree with the terminal predicate on every simulated block, including the rupture penalty on every event. The full planner retains its existing search, particle count, rollout rule and recovery. The history variant uses the known model structure: a single constant growth rate determines crack length from the initial condition and number of blocks since repair. It integrates the likelihood of all past observations and survival over 8,192 prior quantiles, then supplies 50 representative particles to the original search. It has no access to the component's true rate.

See [closed-loop results](closed-loop-summary.txt) and [per-episode outcomes](closed-loop.csv). These comparisons use the same 200 previously examined components and are exploratory. The grid estimator exploits the one-dimensional crack model and does not directly generalize to the warehouse. Additional crack headline comparisons, including corrected CE-mean and matched OLF with replanning, are outside this diagnostic.

## Files and reproduction

Use Julia 1.12.6, one Julia thread, and the repository environment at `WareHouse/warehouse_robots/env`. The frozen inputs are the original files under `../confirm-v1/crack` and `../corrected-v1/crack`. All Julia files run from any working directory if supplied with the correct project path.

- `rupture_events.jl [suite_directory]` replays the recorded commands through the actual integrator, compares callback and model outcomes, and checks the reconstructed return. Default suite is the fresh batch. Its outputs are [development](events-development.csv) and [fresh](events-fresh.csv).
- `replay.jl`, once per POLICY_SALT (0 or 11400714819323198485), reproduces the originally recorded failures. `history_risk.jl GRID_SIZE` estimates their risks from full histories. Results are joined by arm, seed index and block in [reported-failure-decisions.csv](reported-failure-decisions.csv). `reference_search.jl` uses the original leaf rule for both diagnostics.
- `python3 check_archives.py` reads the raw archived diagnostic rows and reproduces [the accounting and risk summary](archive-summary.txt).
- `check_transitions.jl` compared 4,790 common run starts across the 200 fresh rates using the archived model. Batched filter and environment transitions agreed in crack length and terminal decisions. Under the environment transition, a repair from each such state gave the same next length as running from the initial crack at that rate.
- `closed_loop.jl prepare /tmp/crack-grid.jls` creates the corrected simulator grid. Then run `closed_loop.jl run /tmp/crack-grid.jls FIRST LAST OUTPUT.csv` for seed indices 201 through 400 under each policy salt. The deterministic periodic arm runs only at salt 0. Concatenate the chunks with a single header. `compare.jl closed-loop.csv` checks pairing and calculates the return and risk differences using whole seeds as the independent units.
