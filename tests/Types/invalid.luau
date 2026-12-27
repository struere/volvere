--!strict
-- Each marked line must be reported by the type checker.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Volvere = require(ReplicatedStorage.Volvere)

local list = Volvere.list({ count = 10, itemSize = 40 })
local grid = Volvere.grid({ count = 10, itemWidth = 80, itemHeight = 80 })
local budget = Volvere.budget(10, 0.002, function(_i: number) end)

local function wrong()
	Volvere.list({}) -- error: itemSize is required
	Volvere.list({ itemSize = "40" }) -- error: itemSize must be number
	list:SetCount("10") -- error: count must be number
	list:SetItemSize("1", 40) -- error: index must be number
	list:SetItemSizes({ "a" }) -- error: sizes must be { number }
	local badOffset: string = list:GetOffset(1) -- error: GetOffset returns number
	local badIdx: boolean = list:IndexAtOffset(10) -- error: IndexAtOffset returns number
	list:ScrollOffsetFor(1, 200, 0, "middle") -- error: invalid Align literal
	local badRange: number = list:Query(0, 200) -- error: Query returns ListRange
	local badSlots: { string } = list:AssignSlots(1, 5) -- error: AssignSlots returns { SlotAssignment }
	Volvere.grid({ itemWidth = 80 }) -- error: itemHeight is required
	grid:SetViewportWidth("500") -- error: width must be number
	local badCols: string = grid:GetColumns() -- error: GetColumns returns number
	grid:ScrollOffsetFor(1, 200, 0, "top") -- error: invalid Align literal
	Volvere.budget(10, 0.002, function(_i: string) end) -- error: workFn receives number, not string
	local badStep: number = budget:Step() -- error: Step returns boolean
	local badCursor: string = budget:GetCursor() -- error: GetCursor returns number
	list:NonExistent() -- error: unknown method on VirtualList
	print(badOffset, badIdx, badRange, badSlots, badCols, badStep, badCursor)
end

return wrong
