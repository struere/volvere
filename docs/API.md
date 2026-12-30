# Volvere API

- [Module](#module)
- [VirtualList (1D)](#virtuallist-1d)
- [VirtualGrid (2D)](#virtualgrid-2d)
- [BudgetHandle](#budgethandle)
- [Scroll alignment](#scroll-alignment)
- [Exported types](#exported-types)

## Module

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Volvere = require(ReplicatedStorage.Volvere)
```

| Member | Meaning |
| --- | --- |
| `Volvere.list(options)` | Creates a 1D `VirtualList` starting in O(1) fixed-size mode (zero backing arrays). |
| `Volvere.grid(options)` | Creates a 2D `VirtualGrid` with O(1) column calculation, cell geometry, and row windowing. |
| `Volvere.budget(count, budgetSeconds, workFn)` | Creates a `BudgetHandle` that executes `workFn(1..count)` sequentially across frames within `budgetSeconds` per step. |
| `Volvere.VERSION` | Version string (e.g. `"0.1.2"`). |

## VirtualList (1D)

### Construction

```lua
local list = Volvere.list({
	count = 1000,    -- optional, default 0 (non-negative integer)
	itemSize = 40,   -- required, finite > 0 (default size per item)
	gap = 4,         -- optional, default 0 (spacing between adjacent items, finite >= 0)
})
```

Items are 1-indexed (`1 .. count`). Item `i` occupies `[offset(i), offset(i) + size(i))`
where `offset(1) = 0` and `offset(i) = sum_{k=1}^{i-1} (size(k) + gap)`. Total extent is
`0` when `count == 0`, and `sum_{k=1}^{count} size(k) + (count - 1) * gap` when `count >= 1`
(no trailing gap after the last item).

### Methods

| Method | Complexity | Meaning |
| --- | --- | --- |
| `list:SetCount(count)` | O(1) fixed; O(log N) shrink; O(K + log² N) grow | Updates item count. Growing in variable mode initializes newly appended items to `options.itemSize`. Setting count to `0` resets to lightweight fixed mode. |
| `list:GetCount()` | O(1) | Returns current item count. |
| `list:SetItemSize(index, size)` | O(1) no-op or O(log N); O(N) on first lazy promotion | Sets item `index`'s size (`>= 0`, allowing `0` for collapsed items). Lazily promotes from fixed mode to Fenwick tree on the first size differing from `options.itemSize`. |
| `list:SetItemSizes(sizes)` | O(N) | Replaces item count and all item sizes in a single linear-time Fenwick tree build. Copies the input array so later caller mutations cannot corrupt internal state. |
| `list:GetItemSize(index)` | O(1) | Returns the size of 1-based item `index`. |
| `list:GetOffset(index)` | O(1) fixed; O(log N) variable | Returns the start coordinate of 1-based item `index` (including gaps). |
| `list:GetTotalSize()` | O(1) | Returns the total content size (`0` when empty). |
| `list:IndexAtOffset(offset)` | O(1) fixed; O(log N) variable | Returns the 1-based item index covering `offset`, clamped to `1..count`, or `0` if `count == 0`. |
| `list:Query(scrollOffset, viewportSize, overscan?)` | O(1) fixed; O(log N) variable | Computes the visible item range for `[scrollOffset, scrollOffset + viewportSize)` expanded by `overscan` items on each side (default `0`). |
| `list:ScrollOffsetFor(index, viewportSize, currentOffset, align?)` | O(1) fixed; O(log N) variable | Computes the clamped target scroll offset to reveal `index` under `align` (default `"nearest"`). Returns `0` when empty; clamps `index` to `1..count`. |
| `list:AssignSlots(firstIndex, lastIndex, slotCount?)` | O(K) fixed; O(log N + K) variable | Returns `{ SlotAssignment }` mapping each index `i` in `firstIndex..lastIndex` to stable circular slot `((i - 1) % capacity) + 1`, where `capacity = math.max(lastIndex - firstIndex + 1, slotCount or 0)`. |

### `ListRange` invariants

`list:Query(scrollOffset, viewportSize, overscan?)` returns:

```lua
{
	firstIndex: number,     -- 1 when empty (so `for i = r.firstIndex, r.lastIndex` runs 0 times)
	lastIndex: number,      -- 0 when empty
	totalSize: number,      -- equal to list:GetTotalSize()
	paddingBefore: number,  -- start offset of firstIndex (0 when empty)
	paddingAfter: number,   -- remaining extent after lastIndex (totalSize when empty)
	visibleCount: number,   -- number of items in [firstIndex, lastIndex] (0 when empty)
}
```

Whenever `visibleCount > 0`, the layout identity holds exactly:

```text
paddingBefore + (offset(lastIndex) + size(lastIndex) - offset(firstIndex)) + paddingAfter == totalSize
```

### `SlotAssignment`

Each element returned by `list:AssignSlots(firstIndex, lastIndex, slotCount?)` is:

```lua
{
	slot: number,   -- 1..capacity circular pool index: ((index - 1) % capacity) + 1
	index: number,  -- 1-based data item index
	offset: number, -- item start coordinate along the scroll axis
	size: number,   -- item size along the scroll axis
}
```

Pass a constant `slotCount` equal to your recycled UI pool size (at least the
maximum visible + overscan item count) so every visible item retains the same
UI slot even when the number of visible items fluctuates by 1 across partial
scroll positions or variable heights.

## VirtualGrid (2D)

### Construction

```lua
local grid = Volvere.grid({
	count = 500,     -- optional, default 0
	itemWidth = 96,  -- required, finite > 0
	itemHeight = 96, -- required, finite > 0
	gapX = 8,        -- optional, default 0
	gapY = 8,        -- optional, default 0
	paddingX = 16,   -- optional, default 0 (applied on both left and right edges)
	paddingY = 16,   -- optional, default 0 (applied on both top and bottom edges)
})
```

Columns start at `1` until `grid:SetViewportWidth(width)` is called.

### Methods

| Method | Complexity | Meaning |
| --- | --- | --- |
| `grid:SetCount(count)` | O(1) | Updates total cell count. |
| `grid:GetCount()` | O(1) | Returns total cell count. |
| `grid:SetViewportWidth(width)` | O(1) | Recomputes `columns = math.max(1, math.floor((width - 2 * paddingX + gapX) / (itemWidth + gapX)))`. |
| `grid:GetColumns()` | O(1) | Returns current column count (`>= 1`). |
| `grid:GetRowCount()` | O(1) | Returns total row count (`0` when empty, else `ceil(count / columns)`). |
| `grid:GetTotalHeight()` | O(1) | Returns `0` when empty, else `2 * paddingY + rows * (itemHeight + gapY) - gapY`. |
| `grid:GetCellRect(index)` | O(1) | Zero-allocation tuple return `(x, y, width, height)` for 1-based cell `index`. |
| `grid:GetCell(index)` | O(1) | Returns a `GridCell` record `{ index, row, column, x, y, width, height }` (1-based `row` and `column`). |
| `grid:Query(scrollOffset, viewportHeight, overscan?)` | O(1) | Returns `GridRange` (`firstIndex`, `lastIndex`, `firstRow`, `lastRow`, `columns`, `totalHeight`) expanded by `overscan` rows on each side (default `0`). Empty queries return `firstIndex = 1, lastIndex = 0, firstRow = 1, lastRow = 0`. |
| `grid:ScrollOffsetFor(index, viewportHeight, currentOffset, align?)` | O(1) | Computes clamped target vertical scroll offset for the row containing `index`. |

## BudgetHandle

```lua
local job = Volvere.budget(count, budgetSeconds, workFn)
```

Runs `workFn(index)` sequentially for `index = 1 .. count` across one or more
`:Step()` calls.

| Method | Meaning |
| --- | --- |
| `handle:Step(budgetSeconds?)` | Runs `workFn(cursor + 1)` sequentially while `os.clock() - start < limit`, where `limit` defaults to the constructor's `budgetSeconds`. Always executes **at least 1 step** when not already done so work never starves on slow frames or with a `0` budget. Returns `true` when finished or cancelled, `false` if more work remains. |
| `handle:IsDone()` | Returns `true` if all `count` items have been processed or the handle was cancelled. |
| `handle:GetCursor()` | Returns the last started/completed 1-based item index (`0` before the first step, `count` when complete). |
| `handle:Reset()` | Resets cursor to `0` and clears cancellation so the work can be stepped again from index `1`. |
| `handle:Cancel()` | Cancels remaining work immediately (safe to call from inside `workFn` as well as externally). |

## Scroll alignment

Both `VirtualList:ScrollOffsetFor` and `VirtualGrid:ScrollOffsetFor` accept an
optional `Align` string (`"start" | "center" | "end" | "nearest"`, default
`"nearest"`):

- `"start"`: aligns the item's leading edge with the viewport's leading edge.
- `"center"`: centers the item inside the viewport.
- `"end"`: aligns the item's trailing edge with the viewport's trailing edge.
- `"nearest"`: leaves `currentOffset` unchanged if the item is already fully
  inside (or completely spans) the viewport; otherwise scrolls the minimum
  distance to align either its start or end edge.

All alignments clamp the resulting offset to `[0, math.max(0, totalSize - viewportSize)]`.

## Exported types

`src/init.luau` exports all public types for `--!strict` consumers:

- `Align`
- `ListOptions`
- `ListRange`
- `SlotAssignment`
- `VirtualList`
- `GridOptions`
- `GridCell`
- `GridRange`
- `VirtualGrid`
- `BudgetHandle`
- `Volvere`
