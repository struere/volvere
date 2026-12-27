--!strict
-- Benchmarks for Volvere:
--   1. 100k fixed-size VirtualList Query + GetOffset + IndexAtOffset
--   2. 100k variable-size Fenwick VirtualList O(N) build, O(log N) Query, and random SetItemSize updates
--   3. 100k 2D VirtualGrid Query + GetCellRect
--   4. Circular slot assignment (AssignSlots) on fixed and variable lists
--
-- Usage:
--   lune run benchmarks/bench.luau
--   powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 lune run benchmarks/bench.luau --rounds 11

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")

local mode = "interpreted"
local rounds = 7
local warmup = 2

do
	local args = process.args
	local i = 1
	while i <= #args do
		local a = args[i]
		if a == "--mode" then
			i += 1
			mode = args[i]
		elseif a == "--rounds" then
			i += 1
			rounds = assert(tonumber(args[i]), "bad --rounds")
		elseif a == "--warmup" then
			i += 1
			warmup = assert(tonumber(args[i]), "bad --warmup")
		else
			error(`unknown arg: {a}`)
		end
		i += 1
	end
end

local isNative = mode == "native"
assert(mode == "interpreted" or mode == "native", `--mode must be interpreted or native, got {mode}`)

local function loadVolvere(): any
	local source = fs.readFile("src/init.luau")
	local body = string.gsub(source, "^%s*(%-%-![^\n]*\n)+", "")
	local header = if isNative then "--!native\n--!optimize 2\n" else "--!optimize 2\n"
	local chunk = luau.load(`{header}{body}`, { debugName = "Volvere", codegenEnabled = isNative })
	return (chunk :: any)()
end

local Volvere = loadVolvere()

local function median(samples: { number }): number
	table.sort(samples)
	local mid = #samples // 2
	if #samples % 2 == 1 then
		return samples[mid + 1]
	end
	return (samples[mid] + samples[mid + 1]) * 0.5
end

local function bench(name: string, ops: number, fn: () -> number)
	for _ = 1, warmup do
		fn()
	end
	local samples = table.create(rounds)
	local sink = 0
	for r = 1, rounds do
		local t0 = os.clock()
		sink += fn()
		local elapsed = os.clock() - t0
		samples[r] = elapsed
	end
	local medSec = median(samples)
	local nsPerOp = (medSec / ops) * 1e9
	local mOpsPerSec = (ops / medSec) / 1e6
	print(string.format("%-42s %8.2f ms | %8.1f ns/op | %6.2f Mops/s (sink=%d)", name, medSec * 1e3, nsPerOp, mOpsPerSec, sink % 1000))
end

local N = 100000

-- Pre-generate deterministic pseudo-random sizes and scroll offsets
local sizes100k = table.create(N)
local updateIdx = table.create(10000)
local updateVal = table.create(10000)
local scrollOffsets = table.create(10000)

do
	local state = 0x12345678
	local function nextRand(): number
		state = bit32.bxor(state, bit32.lshift(state, 13))
		state = bit32.bxor(state, bit32.rshift(state, 17))
		state = bit32.bxor(state, bit32.lshift(state, 5))
		return state
	end
	for i = 1, N do
		sizes100k[i] = 24 + (nextRand() % 72)
	end
	for i = 1, 10000 do
		updateIdx[i] = (nextRand() % N) + 1
		updateVal[i] = 20 + (nextRand() % 80)
		scrollOffsets[i] = nextRand() % 4000000
	end
end

print(`Volvere {Volvere.VERSION} benchmark (mode={mode}, rounds={rounds}, N={N})`)
print(string.rep("-", 96))

-- 1. 100k Fixed-size VirtualList Query
do
	local list = Volvere.list({ count = N, itemSize = 40, gap = 4 })
	local ops = 100000
	bench("list_fixed_100k_query", ops, function()
		local acc = 0
		for i = 1, ops do
			local off = scrollOffsets[(i % 10000) + 1]
			local r = list:Query(off, 600, 2)
			acc += r.firstIndex + r.lastIndex
		end
		return acc
	end)
end

-- 2. 100k Variable-size Fenwick build (SetItemSizes)
do
	local list = Volvere.list({ itemSize = 40, gap = 4 })
	bench("list_var_100k_build_SetItemSizes", 1, function()
		list:SetItemSizes(sizes100k)
		return list:GetTotalSize()
	end)
end

-- 3. 100k Variable-size Fenwick Query
do
	local list = Volvere.list({ itemSize = 40, gap = 4 })
	list:SetItemSizes(sizes100k)
	local ops = 50000
	bench("list_var_100k_fenwick_query", ops, function()
		local acc = 0
		for i = 1, ops do
			local off = scrollOffsets[(i % 10000) + 1]
			local r = list:Query(off, 600, 2)
			acc += r.firstIndex + r.lastIndex
		end
		return acc
	end)
end

-- 4. 100k Variable-size Fenwick random SetItemSize updates
do
	local list = Volvere.list({ itemSize = 40, gap = 4 })
	list:SetItemSizes(sizes100k)
	local ops = 50000
	bench("list_var_100k_fenwick_SetItemSize", ops, function()
		for i = 1, ops do
			local k = (i % 10000) + 1
			list:SetItemSize(updateIdx[k], updateVal[k])
		end
		return list:GetTotalSize()
	end)
end

-- 5. 100k Variable-size Fenwick IndexAtOffset (binary lifting)
do
	local list = Volvere.list({ itemSize = 40, gap = 4 })
	list:SetItemSizes(sizes100k)
	local ops = 100000
	bench("list_var_100k_fenwick_IndexAtOffset", ops, function()
		local acc = 0
		for i = 1, ops do
			acc += list:IndexAtOffset(scrollOffsets[(i % 10000) + 1])
		end
		return acc
	end)
end

-- 6. 100k 2D VirtualGrid Query
do
	local grid = Volvere.grid({ count = N, itemWidth = 96, itemHeight = 96, gapX = 8, gapY = 8, paddingX = 16, paddingY = 16 })
	grid:SetViewportWidth(1080)
	local ops = 100000
	bench("grid_100k_query", ops, function()
		local acc = 0
		for i = 1, ops do
			local off = (scrollOffsets[(i % 10000) + 1]) % 900000
			local r = grid:Query(off, 720, 1)
			acc += r.firstIndex + r.lastIndex
		end
		return acc
	end)
end

-- 7. Circular AssignSlots (20 visible rows, pool=24) on fixed and variable 100k lists
do
	local fixedList = Volvere.list({ count = N, itemSize = 40, gap = 4 })
	local ops = 20000
	bench("list_fixed_100k_AssignSlots_20", ops, function()
		local acc = 0
		for i = 1, ops do
			local first = (i % 90000) + 1
			local slots = fixedList:AssignSlots(first, first + 19, 24)
			acc += slots[1].slot + slots[20].offset
		end
		return acc
	end)

	local varList = Volvere.list({ itemSize = 40, gap = 4 })
	varList:SetItemSizes(sizes100k)
	bench("list_var_100k_AssignSlots_20", ops, function()
		local acc = 0
		for i = 1, ops do
			local first = (i % 90000) + 1
			local slots = varList:AssignSlots(first, first + 19, 24)
			acc += slots[1].slot + slots[20].offset
		end
		return acc
	end)
end
