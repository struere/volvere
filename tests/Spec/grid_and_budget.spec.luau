--!strict
-- Specs for 2D VirtualGrid and frame-time BudgetHandle.

local Loader = require("../Harness/Loader")
local Gate = require("../Harness/Gate")
local finished = Gate.watchdog()

local function load(globals: { [string]: any }?): any
	return Loader.new(globals):require("src/init.luau")
end

-- 1. Empty 2D grid and column computation.
do
	local Volvere = load()
	local grid = Volvere.grid({
		itemWidth = 100,
		itemHeight = 80,
		gapX = 10,
		gapY = 12,
		paddingX = 20,
		paddingY = 16,
	})
	assert(grid:GetCount() == 0)
	assert(grid:GetColumns() == 1)
	assert(grid:GetRowCount() == 0)
	assert(grid:GetTotalHeight() == 0)

	local emptyRange = grid:Query(0, 500, 2)
	assert(emptyRange.firstIndex == 1 and emptyRange.lastIndex == 0)
	assert(emptyRange.firstRow == 1 and emptyRange.lastRow == 0)
	assert(emptyRange.columns == 1 and emptyRange.totalHeight == 0)
	assert(grid:ScrollOffsetFor(1, 500, 0, "start") == 0)

	-- Exact column breakpoints for itemWidth=100, gapX=10, paddingX=20:
	-- 1 col: 140, 2 cols: 250, 3 cols: 360, 4 cols: 470
	grid:SetViewportWidth(0)
	assert(grid:GetColumns() == 1, "min columns is 1 even at width 0")
	grid:SetViewportWidth(140)
	assert(grid:GetColumns() == 1)
	grid:SetViewportWidth(249)
	assert(grid:GetColumns() == 1)
	grid:SetViewportWidth(250)
	assert(grid:GetColumns() == 2)
	grid:SetViewportWidth(359)
	assert(grid:GetColumns() == 2)
	grid:SetViewportWidth(360)
	assert(grid:GetColumns() == 3)
	grid:SetViewportWidth(470)
	assert(grid:GetColumns() == 4)
end

-- 2. Cell rectangles, cell metadata, partial last row, and Query math.
do
	local Volvere = load()
	local grid = Volvere.grid({
		count = 10,
		itemWidth = 100,
		itemHeight = 80,
		gapX = 10,
		gapY = 12,
		paddingX = 20,
		paddingY = 16,
	})
	grid:SetViewportWidth(360) -- 3 columns, 4 rows (row 4 has only item 10)
	assert(grid:GetColumns() == 3)
	assert(grid:GetRowCount() == 4)
	-- totalHeight = 2*16 + 4*80 + 3*12 = 32 + 320 + 36 = 388
	assert(grid:GetTotalHeight() == 388)

	local x1, y1, w1, h1 = grid:GetCellRect(1)
	assert(x1 == 20 and y1 == 16 and w1 == 100 and h1 == 80)
	local x2, y2 = grid:GetCellRect(2)
	assert(x2 == 130 and y2 == 16)
	local x3, y3 = grid:GetCellRect(3)
	assert(x3 == 240 and y3 == 16)
	local x4, y4 = grid:GetCellRect(4)
	assert(x4 == 20 and y4 == 108) -- 16 + 80 + 12
	local x10, y10 = grid:GetCellRect(10)
	assert(x10 == 20 and y10 == 292) -- 16 + 3 * 92

	local cell = grid:GetCell(5)
	assert(cell.index == 5 and cell.row == 2 and cell.column == 2)
	assert(cell.x == 130 and cell.y == 108 and cell.width == 100 and cell.height == 80)

	-- Row vertical bounds:
	-- row 1: [16, 96), gap: [96, 108)
	-- row 2: [108, 188), gap: [188, 200)
	-- row 3: [200, 280), gap: [280, 292)
	-- row 4: [292, 372), bottom padding: [372, 388)

	-- Top viewport [0, 100) touches only row 1
	local q1 = grid:Query(0, 100, 0)
	assert(q1.firstRow == 1 and q1.lastRow == 1 and q1.firstIndex == 1 and q1.lastIndex == 3)
	assert(q1.columns == 3 and q1.totalHeight == 388)

	-- Viewport [96, 200) starts right after row 1 and ends right before row 3 -> only row 2
	local q2 = grid:Query(96, 104, 0)
	assert(q2.firstRow == 2 and q2.lastRow == 2 and q2.firstIndex == 4 and q2.lastIndex == 6)

	-- Same with overscan 1 -> rows 1..3 (indices 1..9)
	local q2Over = grid:Query(96, 104, 1)
	assert(q2Over.firstRow == 1 and q2Over.lastRow == 3 and q2Over.firstIndex == 1 and q2Over.lastIndex == 9)

	-- Viewport touching only row 4 [292, 388) -> partial last row clamps lastIndex to 10
	local q4 = grid:Query(292, 100, 0)
	assert(q4.firstRow == 4 and q4.lastRow == 4 and q4.firstIndex == 10 and q4.lastIndex == 10)

	-- Viewport strictly inside top padding [0, 16) or bottom padding [372, 388) -> empty
	assert(grid:Query(0, 16, 0).lastIndex == 0)
	assert(grid:Query(372, 16, 0).lastIndex == 0)
	-- Viewport strictly inside vertical gap [96, 108) -> empty without overscan, rows 1..2 with overscan 1
	assert(grid:Query(96, 12, 0).lastIndex == 0)
	local qGapOver = grid:Query(96, 12, 1)
	assert(qGapOver.firstRow == 1 and qGapOver.lastRow == 2 and qGapOver.firstIndex == 1 and qGapOver.lastIndex == 6)

	-- ScrollOffsetFor on grid (totalHeight = 388, viewport = 150 -> maxScroll = 238)
	-- Item 5 is in row 2: [108, 188)
	assert(grid:ScrollOffsetFor(5, 150, 0, "start") == 108)
	assert(grid:ScrollOffsetFor(5, 150, 0, "end") == 38) -- 188 - 150
	assert(grid:ScrollOffsetFor(5, 150, 0, "center") == 73) -- 108 + (80 - 150)/2
	assert(grid:ScrollOffsetFor(5, 150, 0, "nearest") == 38)
	assert(grid:ScrollOffsetFor(5, 150, 50, "nearest") == 50) -- [50, 200) fully contains [108, 188)
	assert(grid:ScrollOffsetFor(5, 150, 120, "nearest") == 108)
	assert(grid:ScrollOffsetFor(10, 150, 0, "start") == 238) -- clamped to maxScroll
end

-- 3. Large 2D grid (100,000 cells) & SetCount changes.
do
	local Volvere = load()
	local grid = Volvere.grid({ count = 100000, itemWidth = 64, itemHeight = 64, gapX = 8, gapY = 8 })
	grid:SetViewportWidth(720) -- (720 + 8) // 72 = 10 columns
	assert(grid:GetColumns() == 10)
	assert(grid:GetRowCount() == 10000)
	assert(grid:GetTotalHeight() == 10000 * 72 - 8)

	local q = grid:Query(5000 * 72, 360, 1)
	assert(q.firstRow == 5000 and q.lastRow == 5006)
	assert(q.firstIndex == 49991 and q.lastIndex == 50060)

	grid:SetCount(0)
	assert(grid:GetCount() == 0 and grid:GetTotalHeight() == 0)
end

-- 4. Frame-time BudgetHandle with deterministic fake os.clock().
do
	local now = 0
	local fakeOs = setmetatable({
		clock = function(): number
			return now
		end,
	}, { __index = os })
	local Volvere = load({ os = fakeOs })

	local processed: { number } = {}
	-- Each work item advances fake clock by 0.001s (1ms)
	local handle = Volvere.budget(10, 0.0025, function(index: number)
		table.insert(processed, index)
		now += 0.001
	end)

	assert(not handle:IsDone(), "not done before stepping")
	assert(handle:GetCursor() == 0, "initial cursor is 0")

	-- Step 1: 0 -> 0.001 -> 0.002 -> 0.003 (>= 0.0025), runs items 1, 2, 3
	assert(handle:Step() == false)
	assert(handle:GetCursor() == 3 and #processed == 3)
	assert(not handle:IsDone())

	-- Step 2 with override budget 0: MUST still run at least 1 step so it never starves!
	assert(handle:Step(0) == false)
	assert(handle:GetCursor() == 4 and processed[4] == 4)

	-- Step 3 with large override budget finishes remaining items 5..10
	assert(handle:Step(1.0) == true)
	assert(handle:IsDone() and handle:GetCursor() == 10 and #processed == 10)
	for i = 1, 10 do
		assert(processed[i] == i, `item {i} processed in exact sequential order`)
	end

	-- Extra Step when already done is a safe no-op returning true
	assert(handle:Step() == true)
	assert(#processed == 10)

	-- Reset allows re-running from index 1
	table.clear(processed)
	handle:Reset()
	assert(not handle:IsDone() and handle:GetCursor() == 0)
	assert(handle:Step(0) == false)
	assert(handle:GetCursor() == 1 and processed[1] == 1)

	-- Cancel stops immediately and marks IsDone() == true
	handle:Cancel()
	assert(handle:IsDone())
	assert(handle:Step(10) == true)
	assert(handle:GetCursor() == 1 and #processed == 1)

	-- Reset after Cancel clears cancelled state
	handle:Reset()
	assert(not handle:IsDone() and handle:GetCursor() == 0)
	assert(handle:Step(10) == true)
	assert(handle:GetCursor() == 10)

	-- Self-cancel from inside workFn stops loop immediately without calling next item
	local selfCount = 0
	local selfHandle: any
	selfHandle = Volvere.budget(10, 10, function(i: number)
		selfCount += 1
		if i == 3 then
			selfHandle:Cancel()
		end
	end)
	assert(selfHandle:Step() == true)
	assert(selfHandle:IsDone() and selfHandle:GetCursor() == 3 and selfCount == 3)

	-- Self-reset from inside workFn stops current Step immediately with cursor back at 0
	local resetOnce = true
	local resetCalls = 0
	local resetHandle: any
	resetHandle = Volvere.budget(5, 10, function(i: number)
		resetCalls += 1
		if i == 2 and resetOnce then
			resetOnce = false
			resetHandle:Reset()
		end
	end)
	assert(resetHandle:Step() == false)
	assert(resetHandle:GetCursor() == 0 and resetCalls == 2 and not resetHandle:IsDone())
	assert(resetHandle:Step() == true and resetHandle:GetCursor() == 5 and resetCalls == 7)

	-- Zero-count budget handle starts done and never invokes workFn
	local zeroCalled = false
	local zeroHandle = Volvere.budget(0, 0.002, function()
		zeroCalled = true
	end)
	assert(zeroHandle:IsDone() and zeroHandle:GetCursor() == 0)
	assert(zeroHandle:Step() == true and not zeroCalled)
end

-- 5. A division that overflows still gives a finite number of columns.
do
	local Volvere = load()
	local tiny = Volvere.grid({ count = 10, itemWidth = 1e-300, itemHeight = 20 })
	tiny:SetViewportWidth(1e300)
	assert(tiny:GetColumns() == 2 ^ 53 and tiny:GetRowCount() == 1 and tiny:GetTotalHeight() == 20)
	assert(tiny:ScrollOffsetFor(10, 10, 0, "end") == 10)
	local wide = Volvere.grid({ count = 10, itemWidth = 1e308, itemHeight = 20, gapX = 1e308 })
	wide:SetViewportWidth(1e308)
	assert(wide:GetColumns() == 1 and wide:GetRowCount() == 10)
end

-- 6. Validation errors for grid and budget.
do
	local Volvere = load()
	assert(not pcall(Volvere.grid, "bad"))
	assert(not pcall(Volvere.grid, { itemWidth = 0, itemHeight = 50 }))
	assert(not pcall(Volvere.grid, { itemWidth = 50, itemHeight = -1 }))
	assert(not pcall(Volvere.grid, { itemWidth = 50, itemHeight = 50, paddingX = -2 }))
	assert(not pcall(Volvere.budget, -1, 0.01, function() end))
	assert(not pcall(Volvere.budget, 10, -0.01, function() end))
	assert(not pcall(Volvere.budget, 10, 0.01, "not-a-fn"))
end

finished()
print("grid_and_budget.spec: all grid & budget tests passed")
