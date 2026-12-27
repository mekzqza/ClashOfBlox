--!nonstrict
--[[
	เมาส์และนิ้ว: เลื่อนจอ ซูม แตะ และลากตึก
	ใช้ input ปลอมที่ทำตามเอกสาร Roblox (ดู Client:hold ใน world.luau)
		lune run tests/Controls.test.luau
]]
local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local CANCEL = require("@lune/roblox").Enum.UserInputState.Cancel
local GOBLIN = 1
local CELL = 4

local function camera(me)
	return me:controller("CameraController")
end

local function near(actual: number, expected: number, message: string?)
	if math.abs(actual - expected) > 0.01 then
		eq(actual, expected, message)
	end
end

-- กดลงบนตึกหลังนี้ ห่างจากกลางตึก (offX, offZ)
local function pressBuilding(me, kind: string, buildingId: string, offX: number?, offZ: number?)
	local model = me:buildingModel(buildingId)
	local center = model:GetPivot().Position
	local moved = me:_cameraMoved()
	me.aim = { Instance = model.PrimaryPart, Position = center }
	local x, z = center.X - moved.X + (offX or 0), center.Z - moved.Z + (offZ or 0)
	local held = me:hold(kind, x, z)
	me.aim = nil
	return held, x, z
end

-- ช่องของตึกในเซฟ
local function at(me, buildingId: string): string
	local record = me:data().PlayerBuildings[buildingId]
	return `{record[1]},{record[2]}`
end

for _, kind in { "MouseButton1", "Touch" } do
	test(
		`{kind}: ลากพื้น = เลื่อนจอ ไม่ใช่แตะ; แตะเฉยๆ = จุดบนพื้นตรงนั้น`,
		function()
			local me, world = World.solo()
			local taps = me:record("LOCAL_GROUND_TAP")
			local before = camera(me):GetFocus()
			local held = me:hold(kind, 100, 100)
			held:moveTo(130, 60)
			near(camera(me):GetFocus().X, before.X - 30, "the ground follows the pointer")
			near(camera(me):GetFocus().Z, before.Z + 40)
			held:up()
			eq(#taps, 0, "panning is not a tap")
			world:step(3)

			local moved = me:_cameraMoved()
			held = me:hold(kind, 50, 70)
			held:moveTo(53, 72)
			held:up()
			eq(#taps, 1)
			ok(
				math.abs(taps[1].X - (50 + moved.X)) <= 6 and math.abs(taps[1].Z - (70 + moved.Z)) <= 6,
				"where it was pressed"
			)
			world:check()
		end
	)

	test(
		`{kind}: ลากตึกไปตามระยะที่ลาก ไม่กระโดดตอนเริ่มจับ`,
		function()
			local me, world = World.solo({ PlayerBuildings = { mine = { 10, 10, 10, 1, 0, 0 } } })
			local requests = me:record("C2S_UPDATE_BUILDING_POSITION")
			local focus = camera(me):GetFocus()

			-- จับที่มุมตึก แล้วปล่อย
			local held = pressBuilding(me, kind, "mine", 5, -5)
			world:step(0.4)
			held:up()
			world:step(1)
			eq(#requests, 0, "it did not move")
			eq(at(me, "mine"), "10,10")

			local x, z
			held, x, z = pressBuilding(me, kind, "mine", 5, -5)
			world:step(0.4)
			held:moveTo(x + 3 * CELL, z - 2 * CELL + 1)
			held:up()
			world:step(1)
			eq(#requests, 1)
			eq(at(me, "mine"), "13,8")
			near(camera(me):GetFocus().X, focus.X, "the camera stays")

			-- กล้องกลับมาใช้ได้หลังวางตึก
			held = me:hold(kind, 100, 100)
			held:moveTo(90, 100)
			near(camera(me):GetFocus().X, focus.X + 10)
			held:up()
			world:check()
		end
	)

	test(
		`{kind}: ปัดเร็วๆ เริ่มบนตึก = เลื่อนจอ ไม่ใช่หยิบตึก`,
		function()
			local me, world = World.solo({ PlayerBuildings = { mine = { 10, 10, 10, 1, 0, 0 } } })
			local before = camera(me):GetFocus()
			local held, x, z = pressBuilding(me, kind, "mine")
			world:step(0.05)
			held:moveTo(x + 20, z)
			world:step(0.5)
			held:moveTo(x + 40, z)
			near(camera(me):GetFocus().X, before.X - 40)
			held:up()
			world:step(1)
			eq(at(me, "mine"), "10,10")
			world:check()
		end
	)

	test(
		`{kind}: เลื่อนจอระหว่าง raid ไม่ทำทหารหล่น; แตะแล้วทหารลงช่องนั้น`,
		function()
			local world = World.new()
			world:rival(8, { PlayerBuildings = { a = { 20, 20, 10, 1, 0, 0 } } })
			world:save(7, { Troops = World.army(5) })
			local me = world:server():join({ UserId = 7, Name = "Me" })
			me:search()
			me:press("Troopcard")
			local drops = me:record("C2S_DEPLOY_TROOP")
			local held = me:hold(kind, 30, 30)
			held:moveTo(60, 60)
			held:up()
			world:step(3)
			eq(#drops, 0, "panning drops nobody")

			local moved = me:_cameraMoved()
			held = me:hold(kind, 10.5 * CELL - moved.X, 12.5 * CELL - moved.Z)
			held:up()
			eq(#drops, 1)
			eq(`{drops[1].UnitEnum}: {drops[1].Gridx},{drops[1].Gridz}`, `{GOBLIN}: 10,12`)
			world:check()
		end
	)
end

test(
	"สองนิ้ว = ซูม ไม่เกินขอบเขต ไม่นับเป็นแตะ และเหลือนิ้วเดียวแล้วจอไม่กระโดด",
	function()
		local me, world = World.solo()
		local taps = me:record("LOCAL_GROUND_TAP")
		local start = camera(me)._zoom
		local first, second = me:hold("Touch", 100, 100), me:hold("Touch", 200, 100)
		second:moveTo(300, 100)
		near(camera(me)._zoom, start / 2, "fingers apart = closer")
		second:moveTo(150, 100)
		near(camera(me)._zoom, start * 2)
		second:moveTo(100, 100)
		eq(camera(me)._zoom, 130, "the limit")
		second:moveTo(5000, 100)
		eq(camera(me)._zoom, 30, "the other limit")

		local focus = camera(me):GetFocus()
		first:up()
		second:moveTo(5010, 100)
		near(camera(me):GetFocus().X, focus.X - 10, "the finger that is left pans")
		second:up()
		eq(#taps, 0)
		world:check()
	end
)

test("signs keep their size in the world: twice as far away = half as big, but what you must read stays", function()
	local me, world = World.solo({ PlayerBuildings = { altar = { 10, 10, 6, 1, 0, 0 }, mine = { 30, 10, 10, 1, 0, 0 } } })
	me:clickBuilding("mine")
	world:step(1)
	local sign, name = me.gui.SummonAltarSign, me.gui.BuildingLabel
	local before, scale, nameWidth = sign.Size.X.Offset, sign.Canvas.UIScale.Scale, name.Size.X.Offset
	camera(me)._zoom = 120
	world:step(3)
	ok(math.abs(sign.Size.X.Offset / before - 0.5) < 0.02, "the sign")
	ok(math.abs(sign.Canvas.UIScale.Scale / scale - 0.5) < 0.02, "and what is on it")
	eq(name.Size.X.Offset, nameWidth)

	-- a sign that is made while zoomed out, and one that is gone
	me:give("PlayerBuildings.altar", { 10, 10, 6, 1, 2e9, 0 })
	world:step(1)
	camera(me)._zoom = 60
	world:step(3)
	ok(math.abs(sign.Size.X.Offset / before - 1) < 0.02)
	world:check()
end)

test(
	"นิ้วที่สองระหว่างลากตึก: ตึกไม่หลุดมือ จอไม่ซูม",
	function()
		local me, world = World.solo({ PlayerBuildings = { mine = { 10, 10, 10, 1, 0, 0 } } })
		local zoom = camera(me)._zoom
		local held, x, z = pressBuilding(me, "Touch", "mine")
		world:step(0.4)
		local other = me:hold("Touch", 300, 300)
		other:moveTo(400, 300)
		held:moveTo(x + 2 * CELL, z)
		other:up()
		held:up()
		world:step(1)
		eq(at(me, "mine"), "12,10")
		eq(camera(me)._zoom, zoom)
		world:check()
	end
)

test("นิ้วที่สองมาก่อนหยิบตึกทัน = ซูม", function()
	local me, world = World.solo({ PlayerBuildings = { mine = { 10, 10, 10, 1, 0, 0 } } })
	local held, x, z = pressBuilding(me, "Touch", "mine")
	world:step(0.1)
	local other = me:hold("Touch", x + 100, z)
	world:step(0.5)
	other:moveTo(x + 200, z)
	near(camera(me)._zoom, 30)
	held:up()
	other:up()
	world:step(1)
	eq(at(me, "mine"), "10,10")
	world:check()
end)

test(
	"การปล่อยที่หายไป (สลับแอป) หรือปล่อยบนปุ่ม ไม่ทำให้จอค้าง",
	function()
		local me, world = World.solo()
		local lost = me:hold("Touch", 100, 100)
		lost.input.UserInputState = CANCEL
		local held = me:hold("Touch", 200, 200)
		local before = camera(me):GetFocus()
		held:moveTo(210, 200)
		near(camera(me):GetFocus().X, before.X - 10, "one finger pans, not two")
		held:up()

		me:hold("MouseButton1", 100, 100) -- ปล่อยนอกหน้าต่าง ไม่มี InputEnded
		held = me:hold("MouseButton1", 100, 100)
		world:step(3)
		before = camera(me):GetFocus()
		held:moveTo(110, 100)
		near(camera(me):GetFocus().X, before.X - 10)
		held:up(true) -- ปล่อยบนปุ่ม
		world:step(3)
		before = camera(me):GetFocus()
		held:moveTo(500, 500)
		near(camera(me):GetFocus().X, before.X, "let go")
		world:check()
	end
)

test(
	"ตึกใหม่จากร้าน ลากด้วยนิ้วแล้วกดยืนยัน",
	function()
		local me, world = World.solo({ Crystals = 1000 })
		me.bus:Emit(me.events.LOCAL_TEST_BUILDING, "ArcaneTurret")
		local preview = "fake_building_id_for_preview"
		local building = me:controller("BuildingStore"):GetBuildingData(preview)
		local gridx, gridz = building.Gridx, building.Gridz
		local held, x, z = pressBuilding(me, "Touch", preview)
		world:step(0.4)
		held:moveTo(x + (5 - gridx) * CELL, z + (6 - gridz) * CELL)
		held:up()
		me:press("ConfirmBnt")
		world:step(1)
		local placed = me:data().PlayerBuildings.n5
		ok(placed, "it was built")
		eq(`{placed[1]},{placed[2]}`, "5,6")
		world:check()
	end
)

test(
	"ป้ายชื่อตึก: ชื่ออ่านง่าย ต้นไม้ไม่มี level ตึกที่กำลังสร้างบอกว่ากำลังสร้าง",
	function()
		local me, world = World.solo({
			PlayerBuildings = {
				tree = { 5, 5, 4, 1, 0, 0 },
				new = { 10, 10, 2, 0, 9e9, 0 },
				mine = { 20, 20, 10, 3, 0, 0 },
			},
		})
		me:clickBuilding("mine")
		ok(me:sees("Crystal Mine"))
		ok(me:sees("Level 3"))
		me:clickBuilding("tree")
		eq(me.gui:FindFirstChild("BuildingLevel", true).Text, "")
		me:clickBuilding("new")
		ok(me:sees("Under construction"))
		world:check()
	end
)

process.exit(testkit.run())
