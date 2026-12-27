# Changelog

All notable changes to Volvere are documented here.

## 0.1.0 - 26 December 2026

Initial release of Volvere, part of [Struere](https://github.com/struere).

### Highlights
- **1D `VirtualList` (`Volvere.list`):** O(1) fixed-size arithmetic with lazy promotion to a Fenwick tree (Binary Indexed Tree) on the first non-default item size, O(N) linear `SetItemSizes` build, O(log N) `SetItemSize` updates and binary-lifting `IndexAtOffset` / `Query`, O(1) `GetTotalSize`, incremental O(log N) shrink and O(K + log² N) grow on `SetCount`, all four `ScrollOffsetFor` alignments (`"start" | "center" | "end" | "nearest"`), and stable circular slot mapping (`AssignSlots`).
- **2D `VirtualGrid` (`Volvere.grid`):** responsive O(1) column calculation (`SetViewportWidth`), zero-allocation `GetCellRect` plus structured `GetCell`, row-windowed `Query` with row overscan and partial last-row clamping, and `ScrollOffsetFor`.
- **Frame-time `BudgetHandle` (`Volvere.budget`):** sequential frame-budgeted stepper with guaranteed forward progress (at least 1 item per `:Step()`), per-step budget overrides, `:IsDone()`, `:GetCursor()`, `:Reset()`, and re-entrancy-safe `:Cancel()`.
- **Strict Luau types & release verification:** single-file zero-dependency module (`--!native`, `--!optimize 2`) checked with `luau-lsp 1.70.1`, Darklua minification, Argon `.rbxm` models, differential Fenwick-tree fuzz specs, and 100k-item benchmarks.
