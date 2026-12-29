--!strict
-- Specs for 1D VirtualList in Fenwick-tree variable-size mode:
-- Lazy promotion, O(N) SetItemSizes, O(log N) SetItemSize, SetCount grow/shrink,
-- zero-size items, and differential fuzzing against a naive O(N) prefix-sum
-- oracle across gaps, IndexAtOffset, Query, ScrollOffsetFor, and AssignSlots.

local Loader = require("../Harness/Loader")
local Gate = require("../Harness/Gate")
local finished = Gate.watchdog()

local function load(): any
	return Loader.new():require("src/init.luau")
end

-- Deterministic PRNG (xorshift32) for reproducible differential fuzzing.
local function makeRng(seed: number): () -> number
	local state = seed
	return function(): number
		state = bit32.bxor(state, bit32.lshift(state, 13))
		state = bit32.bxor(state, bit32.rshift(state, 17))
		state = bit32.bxor(state, bit32.lshift(state, 5))
		return state
	end
end

-- Naive O(N) reference oracle for variable-size list geometry.
type Oracle = {
	sizes: { number },
	defaultSize: number,
	gap: number,
}

local function oracleTotalSize(o: Oracle): number
	local n = #o.sizes
	if n == 0 then
		return 0
	end
	local sum = 0
	for i = 1, n do
		sum += o.sizes[i]
	end
	return sum + (n - 1) * o.gap
end

local function oracleOffset(o: Oracle, index: number): number
	local sum = 0
	for i = 1, index - 1 do
		sum += o.sizes[i] + o.gap
	end
	return sum
end

local function oracleIndexAtOffset(o: Oracle, offset: number): number
	local n = #o.sizes
	if n == 0 then
		return 0
	end
	if offset <= 0 then
		return 1
	end
	local total = oracleTotalSize(o)
	if offset >= total then
		return n
	end
	local acc = 0
	for i = 1, n do
		local nextAcc = acc + o.sizes[i] + o.gap
		if nextAcc > offset then
			return i
		end
		acc = nextAcc
	end
	return n
end

local function oracleQuery(o: Oracle, scrollOffset: number, viewportSize: number, overscan: number)
	local n = #o.sizes
	local totalSize = oracleTotalSize(o)
	if n == 0 or viewportSize <= 0 then
		return 1, 0, totalSize, 0, totalSize, 0
	end
	local viewStart = scrollOffset
	local viewEnd = scrollOffset + viewportSize
	if viewEnd <= 0 or viewStart >= totalSize then
		return 1, 0, totalSize, 0, totalSize, 0
	end
	local rawFirst = n + 1
	local rawLast = 0
	local pos = 0
	for i = 1, n do
		local itemStart = pos
		local itemEnd = pos + o.sizes[i]
		if itemEnd > viewStart and i < rawFirst then
			rawFirst = i
		end
		if itemStart < viewEnd then
			rawLast = i
		end
		pos += o.sizes[i] + o.gap
	end
	if rawFirst > rawLast and overscan == 0 then
		return 1, 0, totalSize, 0, totalSize, 0
	end
	local first = math.max(1, rawFirst - overscan)
	local last = math.min(n, rawLast + overscan)
	if first > last then
		return 1, 0, totalSize, 0, totalSize, 0
	end
	local padBefore = oracleOffset(o, first)
	local lastEnd = oracleOffset(o, last) + o.sizes[last]
	local padAfter = math.max(0, totalSize - lastEnd)
	return first, last, totalSize, padBefore, padAfter, last - first + 1
end

local function verifyMatchesOracle(list: any, o: Oracle, label: string)
	local n = #o.sizes
	assert(list:GetCount() == n, `{label}: count mismatch ({list:GetCount()} vs {n})`)
	assert(
		list:GetTotalSize() == oracleTotalSize(o),
		`{label}: totalSize mismatch ({list:GetTotalSize()} vs {oracleTotalSize(o)})`
	)

	-- Verify every item's size and offset
	local running = 0
	for i = 1, n do
		assert(list:GetItemSize(i) == o.sizes[i], `{label}: size[{i}] mismatch`)
		assert(list:GetOffset(i) == running, `{label}: offset[{i}] mismatch ({list:GetOffset(i)} vs {running})`)
		running += o.sizes[i] + o.gap
	end
end

-- 1. Hand-crafted variable-size cases & lazy promotion.
do
	local Volvere = load()
	local list = Volvere.list({ count = 4, itemSize = 20, gap = 5 })
	-- Items: 20, 20, 20, 20 (total = 80 + 15 = 95)
	assert(list:GetTotalSize() == 95)

	-- Promote lazily on first non-default size
	list:SetItemSize(2, 50)
	-- Items: [0,20), [25,75), [80,100), [105,125) -> total = 125
	assert(list:GetTotalSize() == 125)
	assert(list:GetItemSize(1) == 20 and list:GetItemSize(2) == 50 and list:GetItemSize(3) == 20)
	assert(list:GetOffset(1) == 0)
	assert(list:GetOffset(2) == 25)
	assert(list:GetOffset(3) == 80)
	assert(list:GetOffset(4) == 105)

	assert(list:IndexAtOffset(0) == 1)
	assert(list:IndexAtOffset(24.9) == 1)
	assert(list:IndexAtOffset(25) == 2)
	assert(list:IndexAtOffset(79.9) == 2)
	assert(list:IndexAtOffset(80) == 3)
	assert(list:IndexAtOffset(105) == 4)
	assert(list:IndexAtOffset(125) == 4)

	-- Setting back to same value is a no-op
	list:SetItemSize(2, 50)
	assert(list:GetTotalSize() == 125)

	-- Update item 2 to 0 (collapsed item)
	list:SetItemSize(2, 0)
	-- Items: [0,20), [25,25), [30,50), [55,75) -> total = 75
	assert(list:GetTotalSize() == 75)
	assert(list:GetOffset(3) == 30 and list:GetOffset(4) == 55)

	-- SetItemSizes copies input (mutating input afterward does not corrupt list)
	local input = { 10, 20, 30 }
	list:SetItemSizes(input)
	input[2] = 9999
	assert(list:GetCount() == 3)
	assert(list:GetItemSize(2) == 20)
	assert(list:GetTotalSize() == 70) -- 10 + 5 + 20 + 5 + 30

	-- SetItemSizes({}) resets cleanly to empty
	list:SetItemSizes({})
	assert(list:GetCount() == 0 and list:GetTotalSize() == 0 and list:IndexAtOffset(0) == 0)
end

-- 2. Zero-size items with gap == 0 (collapsed rows).
do
	local Volvere = load()
	local list = Volvere.list({ itemSize = 10, gap = 0 })
	local o: Oracle = { sizes = { 0, 0, 20, 0, 30, 0 }, defaultSize = 10, gap = 0 }
	list:SetItemSizes(o.sizes)
	verifyMatchesOracle(list, o, "zero-items")

	for _, scroll in { -10, 0, 5, 19, 20, 25, 49, 50, 60 } do
		for _, vp in { 0, 1, 10, 25, 100 } do
			for _, over in { 0, 1, 2 } do
				local r = list:Query(scroll, vp, over)
				local ef, el, et, epb, epa, ev = oracleQuery(o, scroll, vp, over)
				assert(
					r.firstIndex == ef
						and r.lastIndex == el
						and r.totalSize == et
						and r.paddingBefore == epb
						and r.paddingAfter == epa
						and r.visibleCount == ev,
					`zero-items Query({scroll},{vp},{over}): got ({r.firstIndex},{r.lastIndex},{r.visibleCount}) expected ({ef},{el},{ev})`
				)
			end
		end
	end
end

-- 3. Differential fuzzing across gaps (0, 7), random SetItemSize, SetCount grow/shrink,
--    SetItemSizes, IndexAtOffset, Query, ScrollOffsetFor, and AssignSlots.
for _, gap in { 0, 7 } do
	local Volvere = load()
	local rng = makeRng(0x51A2B3C4 + gap * 97)
	local defaultSize = 32
	local list = Volvere.list({ count = 25, itemSize = defaultSize, gap = gap })
	local o: Oracle = {
		sizes = table.create(25, defaultSize),
		defaultSize = defaultSize,
		gap = gap,
	}

	for step = 1, 120 do
		local op = rng() % 10
		if op <= 4 and #o.sizes > 0 then
			-- Random SetItemSize (including occasional 0-size collapsed rows)
			local idx = (rng() % #o.sizes) + 1
			local newSize = if (rng() % 12) == 0 then 0 else ((rng() % 120) + 1)
			list:SetItemSize(idx, newSize)
			o.sizes[idx] = newSize
		elseif op <= 6 then
			-- Grow SetCount
			local add = (rng() % 35) + 1
			local newCount = #o.sizes + add
			list:SetCount(newCount)
			for i = #o.sizes + 1, newCount do
				o.sizes[i] = defaultSize
			end
		elseif op <= 8 then
			-- Shrink SetCount (sometimes to 0, sometimes partial)
			local newCount = if (rng() % 8) == 0 then 0 else (rng() % (#o.sizes + 1))
			list:SetCount(newCount)
			for i = newCount + 1, #o.sizes do
				o.sizes[i] = nil
			end
		else
			-- Bulk O(N) SetItemSizes
			local newCount = rng() % 80
			local bulk = table.create(newCount)
			for i = 1, newCount do
				bulk[i] = if (rng() % 15) == 0 then 0 else ((rng() % 90) + 1)
			end
			list:SetItemSizes(bulk)
			o.sizes = bulk
		end

		verifyMatchesOracle(list, o, `gap={gap} step={step}`)

		local total = oracleTotalSize(o)
		-- Test 10 random offsets for IndexAtOffset
		for _ = 1, 10 do
			local off = ((rng() % (total + 120)) - 40)
			local got = list:IndexAtOffset(off)
			local exp = oracleIndexAtOffset(o, off)
			assert(got == exp, `gap={gap} step={step} IndexAtOffset({off}): got {got}, expected {exp}`)
		end

		-- Test 6 random Query windows (including exact boundaries and overscan)
		for _ = 1, 6 do
			local scroll = (rng() % (total + 100)) - 30
			local vp = (rng() % 240)
			local over = rng() % 4
			local r = list:Query(scroll, vp, over)
			local ef, el, et, epb, epa, ev = oracleQuery(o, scroll, vp, over)
			assert(
				r.firstIndex == ef
					and r.lastIndex == el
					and r.totalSize == et
					and r.paddingBefore == epb
					and r.paddingAfter == epa
					and r.visibleCount == ev,
				`gap={gap} step={step} Query({scroll},{vp},{over}): got ({r.firstIndex},{r.lastIndex},{r.paddingBefore},{r.paddingAfter},{r.visibleCount}) vs ({ef},{el},{epb},{epa},{ev})`
			)

			-- Verify AssignSlots offsets and sizes match oracle exactly
			local slots = list:AssignSlots(r.firstIndex, r.lastIndex, 24)
			assert(#slots == r.visibleCount)
			local seenSlot: { [number]: boolean } = {}
			for k = 1, #slots do
				local a = slots[k]
				local idx = r.firstIndex + k - 1
				assert(a.index == idx)
				assert(a.offset == oracleOffset(o, idx), "slot offset matches oracle")
				assert(a.size == o.sizes[idx], "slot size matches oracle")
				assert(not seenSlot[a.slot], "slot collision")
				seenSlot[a.slot] = true
			end
		end

		-- Test ScrollOffsetFor for all 4 alignments when non-empty
		if #o.sizes > 0 then
			local idx = (rng() % #o.sizes) + 1
			local vp = (rng() % 300) + 20
			local cur = rng() % (total + 1)
			local itemStart = oracleOffset(o, idx)
			local itemSize = o.sizes[idx]
			local maxScroll = math.max(0, total - vp)
			assert(list:ScrollOffsetFor(idx, vp, cur, "start") == math.clamp(itemStart, 0, maxScroll))
			assert(list:ScrollOffsetFor(idx, vp, cur, "end") == math.clamp(itemStart + itemSize - vp, 0, maxScroll))
			assert(
				list:ScrollOffsetFor(idx, vp, cur, "center")
					== math.clamp(itemStart + (itemSize - vp) * 0.5, 0, maxScroll)
			)
			local near = list:ScrollOffsetFor(idx, vp, cur, "nearest")
			assert(near >= 0 and near <= maxScroll)
		end
	end
end

-- 4. Large-scale 100k variable-size list: O(N) build, O(log N) updates & queries.
do
	local Volvere = load()
	local N = 100000
	local sizes = table.create(N)
	local expectedTotal = 0
	for i = 1, N do
		local s = 24 + (i % 64)
		sizes[i] = s
		expectedTotal += s
	end
	local gap = 4
	expectedTotal += (N - 1) * gap

	local list = Volvere.list({ itemSize = 40, gap = gap })
	list:SetItemSizes(sizes)
	assert(list:GetCount() == N)
	assert(list:GetTotalSize() == expectedTotal)

	-- Random updates and exact total tracking
	local deltaSum = 0
	for k = 1, 500 do
		local idx = ((k * 7919) % N) + 1
		local old = list:GetItemSize(idx)
		local nextSize = 16 + ((k * 31) % 100)
		list:SetItemSize(idx, nextSize)
		deltaSum += (nextSize - old)
	end
	assert(list:GetTotalSize() == expectedTotal + deltaSum)

	local midOff = list:GetOffset(50000)
	assert(list:IndexAtOffset(midOff) == 50000)
	assert(list:IndexAtOffset(midOff + 1) == 50000)
	assert(list:IndexAtOffset(midOff - 1) == 49999)

	local r = list:Query(midOff, 600, 3)
	assert(r.firstIndex == 49997)
	assert(r.visibleCount == r.lastIndex - r.firstIndex + 1)
	assert(r.paddingBefore == list:GetOffset(r.firstIndex))
	local lastEnd = list:GetOffset(r.lastIndex) + list:GetItemSize(r.lastIndex)
	assert(r.paddingBefore + (lastEnd - r.paddingBefore) + r.paddingAfter == r.totalSize)
end

-- Cross Fenwick power-of-two boundaries with fractional sizes and gaps.
do
	local V = load()
	local random = makeRng(103)
	local list = V.list({ count = 0, itemSize = 10.25, gap = 0.125 })
	local sizes = {}
	for round = 1, 256 do
		local count = 1023 + round % 3
		list:SetCount(count)
		for i = #sizes, count + 1, -1 do sizes[i] = nil end
		for i = #sizes + 1, count do sizes[i] = 10.25 end
		for _ = 1, 16 do
			local i = random() % count + 1
			sizes[i] = 1 + (random() % 500) / 10
			list:SetItemSize(i, sizes[i])
		end
		local probe = random() % count + 1
		local offset = 0
		for i, size in sizes do
			if i == probe then
				assert(math.abs(list:GetOffset(i) - offset) < 1e-7)
				assert(list:IndexAtOffset(offset + 1e-6) == i)
				assert(list:IndexAtOffset(offset + size - 1e-6) == i)
				local range = list:Query(offset + 1e-6, size - 2e-6)
				assert(range.firstIndex == i and range.lastIndex == i)
			end
			offset += size + 0.125
		end
		assert(math.abs(list:GetTotalSize() - (offset - 0.125)) < 1e-7)
	end
end

-- Exact power-of-two SetCount grow/shrink after variable mutation.
do
	local V = load()
	local list = V.list({ count = 16, itemSize = 10, gap = 2 })
	list:SetItemSize(8, 30)
	local o: Oracle = { sizes = table.create(16, 10), defaultSize = 10, gap = 2 }
	o.sizes[8] = 30
	for _, target in { 17, 32, 33, 64, 65, 32, 16, 8, 7, 1, 0, 1, 9 } do
		list:SetCount(target)
		if target == 0 then
			table.clear(o.sizes)
		elseif target < #o.sizes then
			for i = target + 1, #o.sizes do o.sizes[i] = nil end
		else
			for i = #o.sizes + 1, target do o.sizes[i] = 10 end
		end
		verifyMatchesOracle(list, o, `pow2-SetCount({target})`)
	end
end

finished()
print("list_variable.spec: all variable-size Fenwick tests passed")
