--!strict
-- Prints best-of-5 timings for Volvere's Fenwick compute kernels.
-- Run with `lune run tools/lib/native_times.luau [--native]`.

local Loader = require("../../tests/Harness/Loader")
local Volvere = Loader.new():require("src/init.luau")

local N = 100000
local sizes = table.create(N)
local queryIdx = table.create(10000)
local updateIdx = table.create(10000)
local updateVal = table.create(10000)

do
	local state = 0x12345678
	local function nextRand(): number
		state = bit32.bxor(state, bit32.lshift(state, 13))
		state = bit32.bxor(state, bit32.rshift(state, 17))
		state = bit32.bxor(state, bit32.lshift(state, 5))
		return state
	end
	for i = 1, N do
		sizes[i] = 24 + (nextRand() % 72)
	end
	for i = 1, 10000 do
		queryIdx[i] = (nextRand() % N) + 1
		updateIdx[i] = (nextRand() % N) + 1
		updateVal[i] = 20 + (nextRand() % 80)
	end
end

local function best(fn: () -> number): number
	fn() -- warmup
	local minDt = math.huge
	local sink = 0
	for _ = 1, 5 do
		local t0 = os.clock()
		sink += fn()
		local dt = os.clock() - t0
		if dt < minDt then
			minDt = dt
		end
	end
	assert(sink ~= 0)
	return minDt
end

local list = Volvere.list({ itemSize = 40, gap = 4 })
local buildDt = best(function()
	list:SetItemSizes(sizes)
	return list:GetTotalSize()
end)

local offsetDt = best(function()
	local acc = 0
	for i = 1, 100000 do
		acc += list:GetOffset(queryIdx[(i % 10000) + 1])
	end
	return acc
end)

local searchTotal = list:GetTotalSize()
local searchDt = best(function()
	local acc = 0
	for i = 1, 50000 do
		acc += list:IndexAtOffset(queryIdx[(i % 10000) + 1] / N * searchTotal)
	end
	return acc
end)

local updateDt = best(function()
	for i = 1, 50000 do
		local k = (i % 10000) + 1
		list:SetItemSize(updateIdx[k], updateVal[k])
	end
	return list:GetTotalSize()
end)

print(
	string.format(
		"SetItemSizes=%.6f GetOffset=%.6f IndexAtOffset=%.6f SetItemSize=%.6f",
		buildDt,
		offsetDt,
		searchDt,
		updateDt
	)
)
