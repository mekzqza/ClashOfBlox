--!nonstrict
--[[
	ตึกบนจอต้องตรงกับเซฟเสมอ ไม่ว่า server จะส่งอะไรมา ซ้ำกี่ครั้ง หรือมาตอนกำลังลากตึกอยู่
		lune run tests/BuildingController.test.luau
]]

local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

-- ช่อง x ที่โมเดลยืนอยู่จริง
local function place(me, buildingId: string): number
	local model = me:buildingModel(buildingId)
	return (me:controller("GridController"):GetFootPrintStart(model:GetPivot().Position, 3, 3))
end

local function occupied(me): number
	local total = 0
	for _ in me:controller("GridController")._occupiedCells do
		total += 1
	end
	return total
end

test("the same record twice changes nothing; a new level replaces the model; nil removes it", function()
	local me = World.solo()
	local controller = me:controller("BuildingController")
	local cells = occupied(me)
	local before = me:buildingModel("n4")
	local record = table.clone(me:data().PlayerBuildings.n4)
	controller:Apply("n4", record)
	eq(me:buildingModel("n4"), before, "same model")
	eq(occupied(me), cells)

	record[5] = 5000
	controller:Apply("n4", record)
	ok(me:buildingModel("n4") ~= before, "a scaffold was added")
	eq(occupied(me), cells)

	controller:Apply("n4", nil)
	eq(me:buildingModel("n4"), nil)
	eq(occupied(me), cells - 9)
	controller:Apply("n4", nil)
end)

test("a refused move goes back to where the save says", function()
	local me, world = World.solo(nil, { latency = 0.3 })
	local controller = me:controller("BuildingController")
	controller:MoveBuilding("n4")
	controller:_moveTo(5, 5)
	me:controller("GridController")._occupiedCells = {} -- client คิดว่าว่าง แต่ server รู้ว่าไม่
	controller:_moveTo(23, 20)
	controller:_confirmMove()
	eq(place(me, "n4"), 23, "waiting for the answer")
	world:step(1)
	eq(place(me, "n4"), 26)
	ok(me:sees("You can't move it there"))
end)

test("collecting from a mine while dragging it does not drop it", function()
	local me = World.solo()
	local controller = me:controller("BuildingController")
	controller:MoveBuilding("n4")
	controller:_moveTo(5, 5)
	local record = table.clone(me:data().PlayerBuildings.n4)
	record[6] += 50
	controller:Apply("n4", record)
	ok(controller._session, "still dragging")
	eq(place(me, "n4"), 5)
	record[4] = 2
	controller:Apply("n4", record)
	eq(controller._session, nil, "the model was replaced, the drag is over")
	eq(place(me, "n4"), 26)
end)

process.exit(testkit.run())
