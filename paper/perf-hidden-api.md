# Hidden-parameter benchmark

Julia 1.12.6, SciMLBase 3.45.0, ModelingToolkit 11.38.2 and OrdinaryDiffEq 7.3.0. Times are minima over nine batches of 5,000 transitions on one thread.

### Prototype built with `op` + `build_initializeprob = false` (the recommended form)

| variant | min | median | bytes/transition |
|---|---|---|---|
| der = 0 (2 unknowns), unpooled (`remake` + `init`) | 15.97 µs | 18.97 µs | 11144 |
| der = 0 (2 unknowns), `pool=1` (`reinit!`) | 1.19 µs | 1.19 µs | 784 |
| `hidden=` (1 unknown), unpooled (`remake` + `init`) | 15.84 µs | 17.03 µs | 10872 |
| `hidden=` (1 unknown), `pool=1` (`reinit!` + `apply_state!`) | **1.18 µs** | 1.18 µs | **672** |

### Same models, prototype with the initializeprob attached (default `ODEProblem`)

| variant | min | median | bytes/transition |
|---|---|---|---|
| der = 0 (2 unknowns), unpooled | 38.83 µs | 39.98 µs | 44088 |
| der = 0 (2 unknowns), `pool=1` | 3.12 µs | 3.14 µs | 3536 |
| `hidden=` (1 unknown), unpooled | 38.86 µs | 44.05 µs | 41880 |
| `hidden=` (1 unknown), `pool=1` | 3.08 µs | 3.09 µs | 3216 |

### The write itself

`apply_state!` for one hidden parameter (the compiled `setp` of the
extension): **18.4 ns, 0 bytes**. It vanishes against the block.
