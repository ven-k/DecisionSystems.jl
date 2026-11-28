# Integrator reuse

Julia 1.12.6, SciMLBase 3.45.0, ModelingToolkit 11.38.2 and OrdinaryDiffEq 7.3.0. Times are the minimum of nine batch means.

### Warehouse (Dyad/MTK-compiled, 8 unknowns, Tsit5, `COLLISION_CB`), one transition, `a = :fast`

| variant | min | median | bytes/transition |
|---|---|---|---|
| unpooled (`remake` + `init`) | 28.43 µs | 28.78 µs | 14408 |
| `pool=1` (`reinit!` + `MTKParameters` restore) | **11.13 µs** | 11.15 µs | **1120** |

2.6× per transition, 13× fewer bytes.

See [default and full specialization measurements](scripts/specialization.tsv) for the matched comparison.

### Warehouse, `propagate` over 60 particles, 8 threads (per particle, `a = :fast`)

| variant | min | median | bytes/particle |
|---|---|---|---|
| unpooled | 12.59 µs | 13.74 µs | 14978 |
| `pool=8` | **3.74 µs** | 4.49 µs | **1692** |

3.4× per particle: 60 particles propagate one 0.5 s block in ~0.22 ms.

### The restore itself (warehouse parameter object: 27 tunables, 56 initials, no discrete/constant/nonnumeric buffers)

| operation | time | bytes |
|---|---|---|
| whole-object `_restore_params!` | 7.8 ns | 0 |
| one compiled `setp` write (the inputs-only alternative) | 0.5 ns | 0 |

Both vanish against the 11 µs block.

### Bitwise check (warehouse)

150/150 pooled transitions (`pool=1` and `pool=8`) identical (`==`) to the
unpooled ones over 50 seeded `rand(rng, initialstate(pomdp))` draws × 3
random actions, and `propagate` pooled == unpooled over the 60-particle set.
Caveat: none of the 150 transitions hit the collision/goal terminal state, so
the `terminate!` branch of `COLLISION_CB` was not exercised by this check (the
callback is stateless and `reinit!` re-initialises callbacks; the core suite
covers callbacks under the pool).

### MTK tank fixture (test suite's `mtk_sys`: 1 unknown, initializeprob attached), one transition

| variant | min | median | bytes/transition |
|---|---|---|---|
| unpooled (`remake` + `init`) | 50.37 µs | 51.89 µs | 42328 |
| `pool=1` | **3.79 µs** | 3.83 µs | **3536** |
