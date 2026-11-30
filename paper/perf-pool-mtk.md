# Integrator reuse

Julia 1.12.6, SciMLBase 3.45.0, ModelingToolkit 11.38.2 and OrdinaryDiffEq 7.3.0, measured 2026-11-30. The package default is now `SciMLBase.FullSpecialize` for prototypes built from a `System`; the warehouse prototype uses it too, so every row below is under FullSpecialize. Times are the minimum of nine batch means.

### Warehouse (Dyad/MTK-compiled, 8 unknowns, Tsit5, `COLLISION_CB`), one transition, `a = :fast`

| variant | min | median | bytes/transition |
|---|---|---|---|
| unpooled (`remake` + `init`) | 13.87 µs | 14.08 µs | 7296 |
| `pool=1` (`reinit!` + `MTKParameters` restore) | **10.53 µs** | 10.58 µs | **1120** |

1.3× per transition, 6.5× fewer bytes.

See [AutoSpecialize and FullSpecialize measurements](scripts/specialization.tsv) for the matched comparison.

### Warehouse, `propagate` over 60 particles, 8 threads (per particle, `a = :fast`)

| variant | min | median | bytes/particle |
|---|---|---|---|
| unpooled | 5.38 µs | 7.09 µs | 7866 |
| `pool=8` | **3.74 µs** | 3.98 µs | **1692** |

1.4× per particle: 60 particles propagate one 0.5 s block in ~0.22 ms.

### The restore itself (warehouse parameter object: 27 tunables, 56 initials, no discrete/constant/nonnumeric buffers)

| operation | time | bytes |
|---|---|---|
| whole-object `_restore_params!` | 9.4 ns | 0 |
| one compiled `setp` write (the inputs-only alternative) | 0.5 ns | 0 |

Both vanish against the 10.5 µs block.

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
| unpooled (`remake` + `init`) | 10.96 µs | 11.42 µs | 15888 |
| `pool=1` | **1.57 µs** | 1.60 µs | **1792** |
