# Volvere

*Volvere*, Latin "to roll / turn". Fast, strictly typed headless virtual list &
2D grid windowing for Roblox and Luau.

Part of [Struere](https://github.com/struere). Zero dependencies and zero UI
coupling — works with any `ScrollingFrame` or custom viewport across Roblox and
standalone Luau.

Release: [v0.1.0](https://github.com/struere/volvere/releases/tag/v0.1.0) · [Documentation & live demo](https://struere.github.io/volvere/)

## Quick start

### Fixed-height 1D virtual list

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Volvere = require(ReplicatedStorage.Volvere)

local list = Volvere.list({
	count = 100_000,
	itemSize = 40,
	gap = 4,
})

scrollingFrame.CanvasSize = UDim2.fromOffset(0, list:GetTotalSize())

local function render()
	local scrollY = scrollingFrame.CanvasPosition.Y
	local viewHeight = scrollingFrame.AbsoluteWindowSize.Y
	local range = list:Query(scrollY, viewHeight, 2)

	-- Circular slot assignment keeps existing rows bound to their same Frames:
	-- scrolling by 1 row rebinds only 1 recycled slot.
	for _, entry in list:AssignSlots(range.firstIndex, range.lastIndex, 24) do
		local row = rowPool[entry.slot]
		row.Position = UDim2.fromOffset(0, entry.offset)
		row.Size = UDim2.new(1, 0, 0, entry.size)
		bindRowData(row, entry.index)
	end
end
```

### Variable-height 1D list (Fenwick tree)

```lua
local list = Volvere.list({ itemSize = 48, gap = 6 })

-- O(N) linear-time build from measured heights.
list:SetItemSizes(measuredHeights)

-- O(log N) dynamic update when a single row expands or collapses.
list:SetItemSize(42, 160)

-- O(log N) hit-test and scroll alignment ("start" | "center" | "end" | "nearest").
local hoveredIndex = list:IndexAtOffset(pointerY)
scrollingFrame.CanvasPosition = Vector2.new(
	0,
	list:ScrollOffsetFor(42, scrollingFrame.AbsoluteWindowSize.Y, scrollingFrame.CanvasPosition.Y, "center")
)
```

### 2D virtual grid

```lua
local grid = Volvere.grid({
	count = 10_000,
	itemWidth = 96,
	itemHeight = 96,
	gapX = 8,
	gapY = 8,
	paddingX = 16,
	paddingY = 16,
})

grid:SetViewportWidth(scrollingFrame.AbsoluteWindowSize.X)
scrollingFrame.CanvasSize = UDim2.fromOffset(0, grid:GetTotalHeight())

local range = grid:Query(scrollingFrame.CanvasPosition.Y, scrollingFrame.AbsoluteWindowSize.Y, 1)
for i = range.firstIndex, range.lastIndex do
	local x, y, w, h = grid:GetCellRect(i)
	positionCell(i, x, y, w, h)
end
```

### Frame-time budgeted work

```lua
local RunService = game:GetService("RunService")

-- Hydrate 2,000 entries across frames using at most 1.5 ms per Heartbeat.
local job = Volvere.budget(2_000, 0.0015, function(index: number)
	prepareItem(index)
end)

local conn
conn = RunService.Heartbeat:Connect(function()
	if job:Step() then
		conn:Disconnect()
	end
end)
```

## Why Volvere

- **Headless and framework-agnostic.** Volvere computes exact window indices,
  pixel offsets, spacer paddings, cell rects, scroll targets, and circular slot
  mappings without owning any Roblox `Instance`s or imposing a UI framework.
- **O(1) fixed mode with lazy O(log N) Fenwick promotion.** Uniform lists run
  with closed-form O(1) arithmetic and zero backing arrays. Calling
  `SetItemSize` with a non-default height lazily promotes to a Binary Indexed
  Tree (Fenwick tree) with O(N) construction, O(log N) updates, O(log N) binary
  lifting queries, O(1) `GetTotalSize()`, and O(log N) incremental shrink/append
  on `SetCount`.
- **Stable circular slot mapping.** `AssignSlots` maps item `i` to
  `((i - 1) % capacity) + 1`, so scrolling by one row rebinds only a single slot
  instead of churning every visible UI element.
- **2D virtual grids and frame-budgeted hydration.** First-class 2D grid
  windowing with responsive column computation and a non-starving frame-time
  budgeted stepper (`Volvere.budget`).
- **Fast and strictly typed.** Single-file zero-dependency Luau module with
  `--!native` and `--!optimize 2`, 8-field `false`-sentinel table layouts, and
  strict exported types verified by `luau-lsp`. See [docs/DESIGN.md](docs/DESIGN.md)
  for architecture and benchmark numbers.

## Install

Download `Volvere.rbxm` from [the latest release](https://github.com/struere/volvere/releases/latest),
or build it yourself with the tools pinned in `rokit.toml`:

```sh
rokit install
lune run tools/verify.luau   # checks everything, then writes both models to build/
```

This produces:
- `build/Volvere.rbxm`: minified, with `--!native` and the Luau types kept.
- `build/Volvere-source.rbxm`: readable source.

Put it in `ReplicatedStorage` (or anywhere your code can require it) under the
name `Volvere`.

## Documentation

- [docs/API.md](docs/API.md) — every method, geometry rule, and exported type.
- [docs/DESIGN.md](docs/DESIGN.md) — Fenwick tree math, table layout, circular slot stability, and benchmarks.
- [CHANGELOG.md](CHANGELOG.md) — release history.

## Development

The tools are pinned in `rokit.toml` (`rokit install`). Run the same release
gate CI runs:

```sh
lune run tools/verify.luau
```

Run benchmarks:

```sh
lune run benchmarks/bench.luau
```

On Windows, pin benchmarks to performance cores via:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 lune run benchmarks/bench.luau --rounds 11
```

### Documentation site

Built with Astro Starlight from the Markdown docs in this repository:

```sh
cd tools/site
npm ci
npm run dev      # live preview
npm run build    # sync docs, build, check links
```

## Licence

MIT. See [LICENSE](LICENSE).
