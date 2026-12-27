--!strict
-- Must type-check with no errors.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Volvere = require(ReplicatedStorage.Volvere)

local version: string = Volvere.VERSION
print(version)

-- 1D VirtualList
local listOpts: Volvere.ListOptions = {
	count = 100,
	itemSize = 40,
	gap = 8,
}
local list: Volvere.VirtualList = Volvere.list(listOpts)
list:SetCount(200)
local listCount: number = list:GetCount()
list:SetItemSize(1, 64)
list:SetItemSizes({ 32, 48, 64 })
local itemSize: number = list:GetItemSize(2)
local offset: number = list:GetOffset(2)
local totalSize: number = list:GetTotalSize()
local indexAt: number = list:IndexAtOffset(50)
local listRange: Volvere.ListRange = list:Query(0, 300, 2)
local listRangeNoOver: Volvere.ListRange = list:Query(0, 300)

local alignStart: Volvere.Align = "start"
local alignCenter: Volvere.Align = "center"
local alignEnd: Volvere.Align = "end"
local alignNearest: Volvere.Align = "nearest"
local scrollTarget1: number = list:ScrollOffsetFor(2, 300, 0, alignStart)
local scrollTarget2: number = list:ScrollOffsetFor(2, 300, 0, alignCenter)
local scrollTarget3: number = list:ScrollOffsetFor(2, 300, 0, alignEnd)
local scrollTarget4: number = list:ScrollOffsetFor(2, 300, 0, alignNearest)
local scrollTarget5: number = list:ScrollOffsetFor(2, 300, 0)

local slots: { Volvere.SlotAssignment } = list:AssignSlots(listRange.firstIndex, listRange.lastIndex, 16)
local slotsDefault: { Volvere.SlotAssignment } = list:AssignSlots(listRangeNoOver.firstIndex, listRangeNoOver.lastIndex)
if #slots > 0 then
	local firstSlot: Volvere.SlotAssignment = slots[1]
	print(firstSlot.slot, firstSlot.index, firstSlot.offset, firstSlot.size)
end
print(
	listCount,
	itemSize,
	offset,
	totalSize,
	indexAt,
	listRange.paddingBefore,
	listRange.paddingAfter,
	listRange.visibleCount,
	scrollTarget1,
	scrollTarget2,
	scrollTarget3,
	scrollTarget4,
	scrollTarget5,
	#slotsDefault
)

-- 2D VirtualGrid
local gridOpts: Volvere.GridOptions = {
	count = 500,
	itemWidth = 96,
	itemHeight = 96,
	gapX = 8,
	gapY = 8,
	paddingX = 16,
	paddingY = 16,
}
local grid: Volvere.VirtualGrid = Volvere.grid(gridOpts)
grid:SetCount(1000)
local gridCount: number = grid:GetCount()
grid:SetViewportWidth(640)
local cols: number = grid:GetColumns()
local rows: number = grid:GetRowCount()
local totalHeight: number = grid:GetTotalHeight()
local gx: number, gy: number, gw: number, gh: number = grid:GetCellRect(1)
local cell: Volvere.GridCell = grid:GetCell(1)
local gridRange: Volvere.GridRange = grid:Query(0, 400, 1)
local gridScroll: number = grid:ScrollOffsetFor(25, 400, 0, "center")
print(
	gridCount,
	cols,
	rows,
	totalHeight,
	gx,
	gy,
	gw,
	gh,
	cell.index,
	cell.row,
	cell.column,
	gridRange.firstRow,
	gridRange.lastRow,
	gridRange.columns,
	gridRange.totalHeight,
	gridScroll
)

-- Frame-time BudgetHandle
local budget: Volvere.BudgetHandle = Volvere.budget(100, 0.002, function(index: number)
	print(index)
end)
local done1: boolean = budget:Step()
local done2: boolean = budget:Step(0.004)
local isDone: boolean = budget:IsDone()
local cursor: number = budget:GetCursor()
budget:Reset()
budget:Cancel()
print(done1, done2, isDone, cursor)

return Volvere
