# Changelog

All notable changes to Volvere are documented here.

## 0.1.2 - 29 December 2026

### Changed
- Renamed a private grid field so that `GetCount`, `GetCell` and `GetCellRect` no longer share a hash
  slot with a pair of fields. `GetCellRect` is 1.38 times as fast in native code and 1.03 times
  interpreted, `GetCell` 1.12 and 1.02 times (Apple M1, Lune 0.11.2, median of 3 processes).

### Fixed
- `grid:SetViewportWidth` could count infinitely many columns with tiny cells or huge widths, which made
  the row count and height `NaN` and `ScrollOffsetFor` throw. Columns now stop at 2^53.

## 0.1.1 - 29 December 2026

### Changed
- **Float binary-lifting step (`src/init.luau`):** `bitUpperBound` and `bitLowerBound` halve `step` with `step *= 0.5` (`while step >= 1`) instead of `bit32.rshift(step, 1)` (removing unused `bit32_rshift`). Keeps `pos` and `step` in doubles with no int/float roundtrips and produces bit-for-bit identical results. On 100k-item paired benchmarks (3 processes, 7 alternating rounds, pinned P-cores): `IndexAtOffset` **1.49×–1.57×** native / **1.08×–1.14×** interpreted; `Query` **1.38×–1.40×** native / **1.07×–1.11×** interpreted; `build`/`GetOffset`/`SetItemSize`/`AssignSlots` tied.
- **Error levels under `-O2` inlining (`src/init.luau`):** validation helpers return error strings instead of calling `error(..., 3)`; each public function raises at level 2 itself so caller file and line survive inlining.
- **Native verification & faster gate:** specs run in both interpreted and native modes (`Loader.luau` without `environment`); `tools/lib/native.luau` checks that `--!native` is set and the Fenwick updates, prefix sums and searches run at least 1.5× faster natively; `Gate.watchdog()` uses a cancellable `task.wait(0.05)` loop instead of `task.delay(15, ...)` (which Lune 0.10.4 waits out after `task.cancel`), eliminating the 15s wait per spec batch.
- **Tests:** added `tests/Spec/errors.spec.luau` checking caller file and line on every public validation error in both modes, plus power-of-two `SetCount` grow/shrink and `BudgetHandle:Reset()`-inside-`workFn` specs.

## 0.1.0 - 26 December 2026

Initial release of Volvere, part of [Struere](https://github.com/struere).

### Highlights
- **1D `VirtualList` (`Volvere.list`):** O(1) fixed-size arithmetic with lazy promotion to a Fenwick tree (Binary Indexed Tree) on the first non-default item size, O(N) linear `SetItemSizes` build, O(log N) `SetItemSize` updates and binary-lifting `IndexAtOffset` / `Query`, O(1) `GetTotalSize`, incremental O(log N) shrink and O(K + log² N) grow on `SetCount`, all four `ScrollOffsetFor` alignments (`"start" | "center" | "end" | "nearest"`), and stable circular slot mapping (`AssignSlots`).
- **2D `VirtualGrid` (`Volvere.grid`):** responsive O(1) column calculation (`SetViewportWidth`), zero-allocation `GetCellRect` plus structured `GetCell`, row-windowed `Query` with row overscan and partial last-row clamping, and `ScrollOffsetFor`.
- **Frame-time `BudgetHandle` (`Volvere.budget`):** sequential frame-budgeted stepper with guaranteed forward progress (at least 1 item per `:Step()`), per-step budget overrides, `:IsDone()`, `:GetCursor()`, `:Reset()`, and re-entrancy-safe `:Cancel()`.
- **Strict Luau types & release verification:** single-file zero-dependency module (`--!native`, `--!optimize 2`) checked with `luau-lsp 1.70.1`, Darklua minification, Argon `.rbxm` models, differential Fenwick-tree fuzz specs, and 100k-item benchmarks.
