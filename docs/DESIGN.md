# Volvere Design & Performance Notes

Volvere is a single-file, zero-dependency headless virtualization engine
(`src/init.luau`) built for [Struere](https://github.com/struere). It separates
scrolling geometry, slot recycling, and frame-budgeted hydration from any UI
framework or `Instance` hierarchy.

## Architecture & Key Techniques

### 1. Dual-Mode 1D VirtualList (O(1) Fixed -> Lazy O(log N) Fenwick Tree)

Most virtual lists in games start with uniform row heights (`itemSize`), and
only a subset ever need per-row dynamic sizes. Volvere pays zero memory or
compute overhead for variable-size support until it is actually used:

- **Fixed-size mode (`_bit == false`):** Stores only scalar metadata in an
  8-field table (`_count`, `_itemSize`, `_gap`, `_stride`, `_totalSum`,
  `_highestBit`, `_sizes`, `_bit`). `GetOffset`, `GetTotalSize`,
  `IndexAtOffset`, `Query`, and `ScrollOffsetFor` all execute in closed-form
  O(1) arithmetic with zero array allocations. Calling `SetItemSize(i, s)` with
  `s == itemSize` is a no-op that stays in fixed mode.
- **Lazy Fenwick tree promotion:** On the first `SetItemSize(i, s)` with
  `s ~= itemSize` (or on `SetItemSizes(sizes)`), Volvere constructs a 1-based
  Binary Indexed Tree (`_bit`) in **O(N) linear time**:

  ```lua
  for i = 1, count do
      local parent = i + bit32.band(i, -i)
      if parent <= count then
          bit[parent] += bit[i]
      end
  end
  ```

### 2. Gap-Folded Prefix Sums & O(log N) Binary Lifting

Rather than storing raw item heights and correcting for `(i - 1) * gap` inside
search loops, Volvere stores the effective stride `e_k = size_k + gap` in each
Fenwick tree leaf. Because `P(i) = sum_{k=1}^{i} (size_k + gap)`:

- `offset(i) = P(i - 1)` — a single Fenwick prefix query.
- `end(i) = offset(i) + size_i = P(i) - gap`.
- `totalSize = P(count) - gap` (tracked in `_totalSum` so `GetTotalSize()` is
  **O(1)** in both modes).
- `IndexAtOffset(offset)` finds the largest `pos` with `P(pos) <= offset` in
  one **O(log N) binary lifting** pass starting from `_highestBit = 1 << (31 - bit32.countlz(count))`
  (compiled to a single hardware `lzcnt`/`clz` instruction under `--!native`),
  avoiding the `O(log^2 N)` penalty of binary search over prefix queries.
- `Query` locates the exact intersecting range `[rawFirst, rawLast]` cleanly
  even across gaps and `0`-size collapsed items:
  - `rawFirst = bitUpperBound(bit, count, highestBit, viewStart + gap) + 1`
    (smallest `i` with `offset(i) + size(i) > viewStart`).
  - `rawLast = bitLowerBound(bit, count, highestBit, viewEnd) + 1`
    (largest `i` with `offset(i) < viewEnd`).

### 3. Incremental `SetCount` Without Full Rebuild

In Fenwick trees, `bit[i]` aggregates `(i - lowbit(i), i]` — it never depends
on indices `> i`:

- **Shrinking (`newCount < oldCount`):** Existing nodes `bit[1 .. newCount]`
  remain 100% valid. Volvere clears trailing entries, updates `_highestBit`,
  and recomputes `_totalSum = bitPrefixSum(bit, newCount)` in **O(log N)**.
- **Growing (`newCount > oldCount`):** For each newly added index
  `i = oldCount + 1 .. newCount` with `left = i - lowbit(i)`:
  - If `left >= oldCount`, every element in `bit[i]` is newly appended:
    `bit[i] = lowbit(i) * stride` in **O(1)**.
  - Otherwise (`left < oldCount`, at most `O(log N)` such indices),
    `bit[i] = (oldTotal - bitPrefixSum(bit, left)) + (i - oldCount) * stride`.
  - Appending one row to a 100,000-item variable list therefore runs in
    **O(log N)** rather than rebuilding all 100,000 entries.

### 4. Stable Circular Slot Recycling (`AssignSlots`)

Naive virtualizers map visible items `first..last` to UI slots `1..K`. When the
user scrolls by a single row, every visible slot shifts by 1 and has to rebind
text, images, and layout. Volvere maps each item `i` to:

```lua
slot = ((i - 1) % capacity) + 1
```

Scrolling by 1 row moves the window from `[a, b]` to `[a + 1, b + 1]`: items
`a + 1 .. b` keep their exact existing slots, and **only 1 slot** is rebound to
`b + 1`. In variable-size mode, `AssignSlots` runs in **O(log N + K)** by
computing `offset(first)` once and advancing by `sizes[i] + gap` in O(1) per
returned slot.

### 5. Eight-Field `false`-Sentinel Layouts

Both `VirtualList` and `VirtualGrid` use exactly **8 fields** initialized with
numeric or `false` sentinels (never `nil`), achieving 100% fill of an 8-slot
Luau `DUPTABLE` with zero hash-table spillover and zero `__index` metatable
fallthrough when reading internal state.

### 6. Non-Starving Frame-Time Budgeting

`Volvere.budget(count, budgetSeconds, workFn)` uses a `repeat ... until` loop
checking `os.clock() - start >= limit` **after** each item. Even if a single
frame spikes or `budgetSeconds == 0`, each `:Step()` call guarantees forward
progress of at least 1 item and respects re-entrant `:Cancel()` or `:Reset()`
calls invoked from inside `workFn`.

## Benchmarks

Measured with [benchmarks/bench.luau](../benchmarks/bench.luau) under Lune
`0.10.4` (interpreted Luau, median of 7 rounds, `N = 100,000` items):

| Benchmark | Median | Per Op | Throughput |
| --- | ---: | ---: | ---: |
| `list_fixed_100k_query` (100k ops) | 68.63 ms | 686.3 ns | 1.46 Mops/s |
| `list_var_100k_build_SetItemSizes` (N=100k) | 16.69 ms | 16.69 ms | O(N) build |
| `list_var_100k_fenwick_query` (50k ops) | 218.97 ms | 4.38 µs | 0.23 Mops/s |
| `list_var_100k_fenwick_SetItemSize` (50k ops) | 14.73 ms | 294.7 ns | 3.39 Mops/s |
| `list_var_100k_fenwick_IndexAtOffset` (100k ops) | 160.68 ms | 1.61 µs | 0.62 Mops/s |
| `grid_100k_query` (100k ops) | 82.80 ms | 828.0 ns | 1.21 Mops/s |
| `list_fixed_100k_AssignSlots_20` (20k ops) | 88.29 ms | 4.41 µs | 0.23 Mops/s |
| `list_var_100k_AssignSlots_20` (20k ops) | 93.75 ms | 4.69 µs | 0.21 Mops/s |
