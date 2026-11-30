# Hidden-parameter benchmark

Julia 1.12.6, SciMLBase 3.45.0, ModelingToolkit 11.38.2 and OrdinaryDiffEq 7.3.0, measured 2026-11-30. The package default is now `SciMLBase.FullSpecialize` for prototypes built from a `System`, and every row below uses it. Times are minima over nine batches of 5,000 transitions on one thread.

### Prototype built with `op` + `build_initializeprob = false` (the recommended form)

| variant | min | median | bytes/transition |
|---|---|---|---|
| der = 0 (2 unknowns), unpooled (`remake` + `init`) | 1.56 µs | 1.58 µs | 4080 |
| der = 0 (2 unknowns), `pool=1` (`reinit!`) | 1.05 µs | 1.06 µs | 656 |
| `hidden=` (1 unknown), unpooled (`remake` + `init`) | 1.53 µs | 1.54 µs | 3744 |
| `hidden=` (1 unknown), `pool=1` (`reinit!` + `apply_state!`) | **1.02 µs** | 1.02 µs | **544** |

### Same models, prototype with the initializeprob attached (default `ODEProblem`)

| variant | min | median | bytes/transition |
|---|---|---|---|
| der = 0 (2 unknowns), unpooled | 5.85 µs | 8.50 µs | 17120 |
| der = 0 (2 unknowns), `pool=1` | 1.58 µs | 1.58 µs | 2048 |
| `hidden=` (1 unknown), unpooled | 5.46 µs | 10.06 µs | 15664 |
| `hidden=` (1 unknown), `pool=1` | 1.50 µs | 1.51 µs | 1744 |

### The write itself

`apply_state!` for one hidden parameter (the compiled `setp` of the
extension): **19.9 ns, 0 bytes**. It vanishes against the block.
