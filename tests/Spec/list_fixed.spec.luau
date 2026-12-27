--!strict
-- Specs for 1D VirtualList in O(1) fixed-size mode:
-- 0 items, 1 item, 100k items, gaps, boundary math, Query/overscan/padding
-- invariants, ScrollOffsetFor across all 4 alignments, circular slot stability,
-- and argument validation.

local Loader = require("../Harness/Loader")
local Gate = require("../Harness/Gate")
local finished = Gate.watchdog()

local function load(): any
	return Loader.new():require("src/init.luau")
end

-- 1. Empty list (count = 0) and default options.
do
	local Volvere = load()
	assert(type(Volvere.VERSION) == "string" and #Volvere.VERSION > 0, "VERSION is set")

	local list = Volvere.list({ itemSize = 40 })
	assert(list:GetCount() == 0, "default count is 0")
	assert(list:GetTotalSize() == 0, "empty total size is 0")
	assert(list:IndexAtOffset(0) == 0, "IndexAtOffset(0) == 0 when empty")
	assert(list:IndexAtOffset(-100) == 0, "IndexAtOffset(-100) == 0 when empty")
	assert(list:IndexAtOffset(500) == 0, "IndexAtOffset(500) == 0 when empty")

	local r = list:Query(0, 400, 2)
	assert(r.visibleCount == 0, "empty query visibleCount == 0")
	assert(r.firstIndex == 1 and r.lastIndex == 0, "empty range is safe for for-loop")
	assert(r.totalSize == 0 and r.paddingBefore == 0 and r.paddingAfter == 0, "empty padding is 0")

	for _, align in { "start", "center", "end", "nearest" } do
		assert(list:ScrollOffsetFor(1, 400, 100, align) == 0, `empty ScrollOffsetFor({align}) == 0`)
	end
	assert(list:ScrollOffsetFor(1, 400, 100) == 0, "empty default ScrollOffsetFor == 0")

	local slots = list:AssignSlots(r.firstIndex, r.lastIndex)
	assert(#slots == 0, "empty AssignSlots returns empty table")
end

-- 2. Single item (count = 1), with and without gap.
do
	local Volvere = load()
	local list = Volvere.list({ count = 1, itemSize = 50, gap = 12 })
	assert(list:GetCount() == 1)
	assert(list:GetItemSize(1) == 50)
	assert(list:GetOffset(1) == 0)
	assert(list:GetTotalSize() == 50, "single item has no trailing gap")
	assert(list:IndexAtOffset(-10) == 1)
	assert(list:IndexAtOffset(0) == 1)
	assert(list:IndexAtOffset(25) == 1)
	assert(list:IndexAtOffset(50) == 1)
	assert(list:IndexAtOffset(1000) == 1)

	local r = list:Query(0, 200)
	assert(r.firstIndex == 1 and r.lastIndex == 1 and r.visibleCount == 1)
	assert(r.totalSize == 50 and r.paddingBefore == 0 and r.paddingAfter == 0)

	local slots = list:AssignSlots(1, 1, 8)
	assert(#slots == 1)
	assert(slots[1].slot == 1 and slots[1].index == 1 and slots[1].offset == 0 and slots[1].size == 50)

	-- Viewport smaller than single item
	assert(list:ScrollOffsetFor(1, 20, 0, "start") == 0)
	assert(list:ScrollOffsetFor(1, 20, 0, "center") == 15)
	assert(list:ScrollOffsetFor(1, 20, 0, "end") == 30)
	assert(list:ScrollOffsetFor(1, 20, 10, "nearest") == 10, "item spans entire viewport -> stay put")
end

-- 3. Fixed-size math with gaps, boundary alignment, and padding invariants.
do
	local Volvere = load()
	-- Items: 1:[0,40), gap:[40,48), 2:[48,88), gap:[88,96), 3:[96,136), ...
	local list = Volvere.list({ count = 10, itemSize = 40, gap = 8 })
	assert(list:GetTotalSize() == 10 * 40 + 9 * 8) -- 472
	for i = 1, 10 do
		assert(list:GetOffset(i) == (i - 1) * 48, `offset({i})`)
		assert(list:GetItemSize(i) == 40, `size({i})`)
	end

	-- Exact boundary checks for IndexAtOffset
	assert(list:IndexAtOffset(0) == 1)
	assert(list:IndexAtOffset(39.9) == 1)
	assert(list:IndexAtOffset(40) == 1)
	assert(list:IndexAtOffset(47.9) == 1)
	assert(list:IndexAtOffset(48) == 2)
	assert(list:IndexAtOffset(95.9) == 2)
	assert(list:IndexAtOffset(96) == 3)
	assert(list:IndexAtOffset(472) == 10)
	assert(list:IndexAtOffset(9999) == 10)

	-- Viewport starts right at end of item 1 (inside gap [40, 48)): item 1 is NOT visible.
	local rGapStart = list:Query(40, 56) -- [40, 96): covers item 2 [48, 88), misses item 1 and item 3 [96, 136)
	assert(rGapStart.firstIndex == 2 and rGapStart.lastIndex == 2 and rGapStart.visibleCount == 1)
	assert(rGapStart.paddingBefore == 48)
	assert(rGapStart.paddingAfter == 472 - 88)

	-- Viewport completely inside gap [40, 48) with overscan 0 -> empty.
	local rInsideGap = list:Query(40, 8, 0)
	assert(rInsideGap.visibleCount == 0 and rInsideGap.firstIndex == 1 and rInsideGap.lastIndex == 0)

	-- Same viewport inside gap with overscan 1 -> items 1 and 2.
	local rInsideGapOver = list:Query(40, 8, 1)
	assert(rInsideGapOver.firstIndex == 1 and rInsideGapOver.lastIndex == 2 and rInsideGapOver.visibleCount == 2)

	-- Overscrolled past start (negative scrollOffset) still shows leading items if viewEnd > 0.
	local rNeg = list:Query(-50, 100) -- [-50, 50) intersects item 1 [0, 40) and item 2 [48, 88)
	assert(rNeg.firstIndex == 1 and rNeg.lastIndex == 2 and rNeg.visibleCount == 2)

	-- Completely before start or past end -> empty.
	assert(list:Query(-100, 50).visibleCount == 0)
	assert(list:Query(472, 100).visibleCount == 0)
	assert(list:Query(500, 100).visibleCount == 0)
	assert(list:Query(0, 0).visibleCount == 0)
	assert(list:Query(0, -10).visibleCount == 0)

	-- Verify exact padding invariant: paddingBefore + renderedSpan + paddingAfter == totalSize
	for _, scroll in { 0, 15, 48, 100, 200, 350, 400 } do
		for _, over in { 0, 1, 3 } do
			local r = list:Query(scroll, 120, over)
			assert(r.visibleCount == r.lastIndex - r.firstIndex + 1)
			local firstStart = list:GetOffset(r.firstIndex)
			local lastEnd = list:GetOffset(r.lastIndex) + list:GetItemSize(r.lastIndex)
			local renderedSpan = lastEnd - firstStart
			assert(r.paddingBefore == firstStart, "paddingBefore == offset(firstIndex)")
			assert(
				r.paddingBefore + renderedSpan + r.paddingAfter == r.totalSize,
				"paddingBefore + renderedSpan + paddingAfter == totalSize"
			)
		end
	end
end

-- 4. 100,000 fixed-size items (O(1) arithmetic, zero array allocation).
do
	local Volvere = load()
	local N = 100000
	local list = Volvere.list({ count = N, itemSize = 36, gap = 4 })
	assert(list:GetCount() == N)
	assert(list:GetTotalSize() == N * 40 - 4) -- 3,999,996
	assert(list:GetOffset(1) == 0)
	assert(list:GetOffset(50000) == 49999 * 40)
	assert(list:GetOffset(N) == (N - 1) * 40)
	assert(list:IndexAtOffset(49999 * 40 + 10) == 50000)

	local r = list:Query(49999 * 40, 400, 2)
	-- Viewport [49999*40, 49999*40 + 400): raw items 50000..50009 (10 items), overscan 2 -> 49998..50011 (14 items)
	assert(r.firstIndex == 49998 and r.lastIndex == 50011 and r.visibleCount == 14)
	assert(r.paddingBefore == 49997 * 40)
	assert(r.paddingAfter == list:GetTotalSize() - (50010 * 40 + 36))

	-- SetItemSize to the same default size stays in fixed mode (no-op).
	list:SetItemSize(50000, 36)
	assert(list:GetTotalSize() == N * 40 - 4)

	-- SetCount grow and shrink in fixed mode.
	list:SetCount(200000)
	assert(list:GetCount() == 200000)
	assert(list:GetTotalSize() == 200000 * 40 - 4)
	list:SetCount(0)
	assert(list:GetCount() == 0 and list:GetTotalSize() == 0)
end

-- 5. ScrollOffsetFor across all 4 alignments and clamping.
do
	local Volvere = load()
	-- 20 items of height 50, no gap -> total 1000, viewport 200 -> maxScroll = 800
	local list = Volvere.list({ count = 20, itemSize = 50 })
	-- Item 10 is [450, 500)
	assert(list:ScrollOffsetFor(10, 200, 0, "start") == 450)
	assert(list:ScrollOffsetFor(10, 200, 0, "end") == 300)
	assert(list:ScrollOffsetFor(10, 200, 0, "center") == 375)
	-- nearest: viewport [0, 200), item below -> align to end (300)
	assert(list:ScrollOffsetFor(10, 200, 0, "nearest") == 300)
	-- nearest: viewport [350, 550), item already fully visible -> keep 350
	assert(list:ScrollOffsetFor(10, 200, 350, "nearest") == 350)
	-- nearest: viewport [460, 660), item partially above -> align to start (450)
	assert(list:ScrollOffsetFor(10, 200, 460, "nearest") == 450)
	-- nearest: viewport [600, 800), item completely above -> align to start (450)
	assert(list:ScrollOffsetFor(10, 200, 600, "nearest") == 450)
	-- default align is "nearest"
	assert(list:ScrollOffsetFor(10, 200, 0) == 300)

	-- Clamping at boundaries
	assert(list:ScrollOffsetFor(1, 200, 500, "end") == 0)
	assert(list:ScrollOffsetFor(1, 200, 500, "center") == 0)
	assert(list:ScrollOffsetFor(20, 200, 0, "start") == 800)
	assert(list:ScrollOffsetFor(20, 200, 0, "center") == 800)
	-- Out-of-bounds index clamps cleanly to [1, count]
	assert(list:ScrollOffsetFor(-5, 200, 500, "start") == 0)
	assert(list:ScrollOffsetFor(999, 200, 0, "end") == 800)
end

-- 6. Stable circular slot assignment: scrolling by 1 row rebinds only 1 slot.
do
	local Volvere = load()
	local list = Volvere.list({ count = 1000, itemSize = 40, gap = 4 })
	local poolSize = 16

	local prevBySlot: { [number]: number } = {}
	local initial = list:AssignSlots(1, 12, poolSize)
	assert(#initial == 12)
	for _, a in initial do
		assert(a.slot >= 1 and a.slot <= poolSize)
		assert(a.offset == list:GetOffset(a.index))
		assert(a.size == 40)
		assert(prevBySlot[a.slot] == nil, "no slot collisions")
		prevBySlot[a.slot] = a.index
	end

	-- Slide window by 1 row 50 times; verify at most 1 slot changes index each step!
	for startIdx = 2, 51 do
		local nextSlots = list:AssignSlots(startIdx, startIdx + 11, poolSize)
		assert(#nextSlots == 12)
		local curBySlot: { [number]: number } = {}
		local rebound = 0
		for _, a in nextSlots do
			assert(curBySlot[a.slot] == nil, "no slot collisions")
			curBySlot[a.slot] = a.index
			if prevBySlot[a.slot] ~= a.index then
				rebound += 1
			end
		end
		assert(rebound == 1, `scrolling by 1 row should rebind exactly 1 slot, rebound {rebound}`)
		prevBySlot = curBySlot
	end

	-- Omitting slotCount uses window size (still rebinds 1 slot per 1-row scroll).
	local a1 = list:AssignSlots(10, 19)
	local a2 = list:AssignSlots(11, 20)
	local map1: { [number]: number } = {}
	for _, x in a1 do
		map1[x.slot] = x.index
	end
	local diffs = 0
	for _, x in a2 do
		if map1[x.slot] ~= x.index then
			diffs += 1
		end
	end
	assert(diffs == 1, "default slotCount circular mapping rebinds only 1 slot")
end

-- 7. Input validation errors.
do
	local Volvere = load()
	assert(not pcall(Volvere.list, "bad"), "options must be table")
	assert(not pcall(Volvere.list, { itemSize = 0 }), "itemSize must be > 0")
	assert(not pcall(Volvere.list, { itemSize = -10 }), "itemSize must be > 0")
	assert(not pcall(Volvere.list, { itemSize = 0 / 0 }), "itemSize must be finite")
	assert(not pcall(Volvere.list, { itemSize = 10, gap = -1 }), "gap must be >= 0")
	assert(not pcall(Volvere.list, { itemSize = 10, count = -1 }), "count must be >= 0")
	assert(not pcall(Volvere.list, { itemSize = 10, count = 1.5 }), "count must be integer")

	local list = Volvere.list({ count = 5, itemSize = 20 })
	assert(not pcall(list.GetOffset, list, 0), "index 0 out of range")
	assert(not pcall(list.GetOffset, list, 6), "index 6 out of range")
	assert(not pcall(list.GetItemSize, list, 1.5), "non-integer index")
	assert(not pcall(list.SetItemSize, list, 1, -5), "negative size")
	assert(not pcall(list.ScrollOffsetFor, list, 1, 100, 0, "invalid"), "invalid align")
	assert(not pcall(list.AssignSlots, list, 1, 3, 0), "slotCount must be >= 1")
end

finished()
print("list_fixed.spec: all fixed-size list tests passed")
