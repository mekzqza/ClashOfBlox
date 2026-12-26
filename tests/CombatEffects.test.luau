--!nonstrict
--[[
	ภาพทุกแบบใน CombatEffects: จบเอง คืนชิ้นส่วนครบ และเลิกทันทีเมื่อสั่ง
		lune run tests/CombatEffects.test.luau
]]
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok
local CFrame, Vector3 = roblox.CFrame, roblox.Vector3

local HERE, THERE = Vector3.new(0, 6, 0), Vector3.new(30, 0, 10)

local function setup()
	local me, world = World.solo()
	return me.side.h:require("ReplicatedStorage.Utils.CombatEffects"), me, world
end

-- ชิ้นส่วนที่มองเห็นอยู่ตอนนี้ และทั้งหมดที่เคยสร้าง
local function parts(me): (number, number)
	local holder = me.pool:FindFirstChild("CombatEffectsInUse")
	local shown, all = 0, 0
	for _, part in if holder then holder:GetDescendants() else {} do
		if part:IsA("BasePart") then
			all += 1
			shown += if part.Transparency < 1 and part.CFrame.Position.Y < 5000 then 1 else 0
		end
	end
	return shown, all
end

local function drawEverything(effects, me)
	local model = World.make("Model", "Troop", me.map)
	model.PrimaryPart = World.make("Part", "Root", model)
	for level = 1, 4 do
		effects.shootArrow(level, HERE, THERE)
	end
	effects.shootArrow(1, HERE, model, { time = 0.2 })
	for _, kind in { "Cannon", "Mortar", "Magic" } do
		effects.shootBall(kind, HERE, THERE)
	end
	effects.shootBall("Cannon", HERE, HERE - Vector3.new(0, 6, 0)) -- ทิ้งลงมาตรงๆ
	for _, name in { "Lightning", "Healing", "Rage" } do
		effects.castSpell(name, THERE, {
			time = 3,
			units = function()
				return { model }
			end,
		})
	end
	for _, kind in { "Crystals", "Aethers" } do
		effects.loot(kind, model, { to = model })
		effects.loot(kind, THERE)
	end
	effects.zap(HERE, THERE)
	effects.beam(HERE, THERE, { time = 1 })
	effects.beam(HERE, THERE)() -- หยุดทันที
	effects.gust(CFrame.new(HERE))
	effects.slash(CFrame.new(HERE), { tilt = 45 })
	effects.hit(HERE)
	effects.explode(THERE)
	effects.explode(HERE, { radius = 3, inAir = true })
	effects.collapse(model)
	effects.deploy(model)
	effects.defeat(model)
	effects.levelUp(model)
	effects.victory(THERE)
end

test(
	"ทุกภาพจบเอง และรอบหน้าใช้ชิ้นส่วนเดิม",
	function()
		local effects, me, world = setup()
		drawEverything(effects, me)
		world:step(0.5)
		ok(parts(me) > 100, "something to see")
		world:step(8)
		local shown, made = parts(me)
		eq(shown, 0)
		drawEverything(effects, me)
		world:step(8)
		local again, total = parts(me)
		eq(again, 0)
		ok(total < made * 1.1, `{made} parts became {total}`)
		world:check()
	end
)

test(
	"clear เลิกทุกภาพทันที และเริ่มใหม่ได้ตามปกติ",
	function()
		local effects, me, world = setup()
		local landed = 0
		for _ = 1, 3 do -- ของที่กระเด็นอยู่ตอนถูกเลิกต้องไม่กินโควตาของรอบต่อไป
			drawEverything(effects, me)
			effects.loot("Crystals", THERE, { pieces = 80 })
			effects.shootBall("Magic", HERE, THERE, {
				time = 1,
				onHit = function()
					landed += 1
				end,
			})
			world:step(0.6)
			effects.clear()
			eq(parts(me), 0)
		end
		world:step(3)
		eq(landed, 0, "the shots that were on their way are gone")

		local collected = 0
		effects.loot("Crystals", THERE, {
			pieces = 20,
			onCollect = function()
				collected += 1
			end,
		})
		world:step(3)
		eq(collected, 20)
		world:check()
	end
)

test(
	"กระสุนถึงเป้าตรงเวลาที่สั่ง และบอกครั้งเดียว",
	function()
		local effects, _, world = setup()
		for _, shoot in
			{
				function(options)
					effects.shootBall("Mortar", HERE, THERE, options)
				end,
				function(options)
					effects.shootArrow(2, HERE, THERE, options)
				end,
			}
		do
			local count = 0
			shoot({
				time = 0.5,
				onHit = function()
					count += 1
				end,
			})
			world:step(0.4)
			eq(count, 0, "still in the air")
			world:step(0.2)
			eq(count, 1)
			world:step(3)
			eq(count, 1)
		end
		world:check()
	end
)

test(
	"ไม่มีโมเดลใน Assets.VFX: ธนูกับแสงดาบแค่ไม่มีภาพ",
	function()
		local effects, me, world = setup()
		me.side.game.ReplicatedStorage.__children.Assets.VFX:RobloxDestroy()
		effects.shootArrow(1, HERE, THERE)
		effects.slash(CFrame.new(HERE))
		world:step(1)
		eq(parts(me), 0)
		world:check()
	end
)

process.exit(testkit.run())
