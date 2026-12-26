--!nonstrict
--[[
	ใช้ Gems ซื้อของ และเติมด้วย Robux: จ่ายแล้วต้องได้ครั้งเดียวเสมอ แม้เซิร์ฟเวอร์ล่มหรือ DataStore ล่ม
		lune run tests/GemShop.test.luau
]]
local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local PRODUCT, PACK = 1111, 80
local DAY = 24 * 3600

-- เปิดขายแพ็กแรก (ในโค้ดจริง Id เป็น 0 จนกว่าเจ้าของเกมจะใส่)
local function sell(...)
	for _, machine in { ... } do
		machine.side.h:require("ReplicatedStorage.Shared.GemShop").PRODUCTS[1].Id = PRODUCT
	end
end

local function savedGems(world): number
	return world:saved(7).Gems
end

-- ── จ่ายด้วย Gems ────────────────────────────────────────────────
test(
	"เติมคลังให้เต็มพอดี ราคาตรงกับที่ปุ่มบอก",
	function()
		local me, world = World.solo({ Crystals = 510, Aethers = 2000, Gems = 40 })
		me:press("BuyGems")
		ok(me:sees("You have 40 Gems"))
		me:pressRow("Storage full")
		ok(me:sees("Your Aethers storage is full"))
		me:pressRow("+1,490 15 Gems")
		world:step(0.5)
		eq(me:data().Crystals, 2000)
		eq(me:data().Gems, 25)
		eq(me:sees("+1,490"), nil)
		me:pressRow("Storage full")
		ok(me:sees("Your Crystals storage is full"))

		me:forge("C2S_BUY_WITH_GEMS", { Offer = "Aethers" })
		world:step(0.5)
		eq(me:data().Gems, 25, "nothing to fill, nothing to pay")
		world:check()
	end
)

test(
	"Gems ไม่พอ: ปุ่มกดไม่ได้ และ server ไม่ยอมถึงจะส่งคำขอเอง",
	function()
		local me, world = World.solo({ Crystals = 0, Aethers = 0, Gems = 19 })
		me:press("BuyGems")
		me:pressRow("20 Gems") -- เติม Crystals ให้เต็ม
		ok(me:sees("Not enough Gems"))
		world:step(5)
		eq(me:sees("Not enough Gems"), nil)
		me:forge("C2S_BUY_WITH_GEMS", { Offer = "Crystals" })
		me:forge("C2S_BUY_WITH_GEMS", { Offer = "Shield" })
		world:step(0.5)
		eq(me:data().Gems, 19)
		eq(me:data().Crystals, 0)
		eq(me:data().ShieldUntil, 0)
		ok(me:sees("Not enough Gems"))
		world:check()
	end
)

test("โล่: กันได้หนึ่งวัน ซื้อซ้อนไม่ได้", function()
	local me, world = World.solo({ Gems = 250 })
	me:press("BuyGems")
	me:pressRow("Shield 1d 100 Gems")
	world:step(0.5)
	local shieldUntil = me:data().ShieldUntil
	ok(math.abs(shieldUntil - (world:time() + DAY)) <= 2)
	eq(me:data().Gems, 150)
	ok(me:sees("1d left"))
	me:forge("C2S_BUY_WITH_GEMS", { Offer = "Shield" })
	world:step(0.5)
	eq(me:data().Gems, 150)
	eq(me:data().ShieldUntil, shieldUntil)
	world:check()
end)

test(
	"มือใหม่ยังไม่มีใครตีได้: ไม่ขายโล่ให้",
	function()
		local me, world = World.solo({ Gems = 250, Raids = 2 })
		me:press("BuyGems")
		eq(me:sees("100 Gems"), nil, "no price")
		me:pressRow("Not needed yet")
		ok(me:sees("You don't need a shield yet"))
		me:forge("C2S_BUY_WITH_GEMS", { Offer = "Shield" })
		world:step(0.5)
		eq(me:data().Gems, 250)
		eq(me:data().ShieldUntil, 0)
		ok(me:sees("nobody can raid you"))
		world:check()
	end
)

-- ── จ่ายด้วย Robux ───────────────────────────────────────────────
test(
	"ยังไม่ได้ใส่ Id: ไม่มีปุ่ม Robux; ใส่แล้วซื้อได้ และตอบ Roblox หลังลงเซฟแล้วเท่านั้น",
	function()
		local me, world, server = World.solo({ Gems = 5 })
		me:press("BuyGems")
		eq(me:sees("Robux"), nil)
		eq(me:sees("Buy"), nil)
		me:press("Close", "Gems")

		sell(me, server)
		me:press("BuyGems")
		world:step(1)
		me:pressRow("80 Gems 49 Robux")
		world:step(0.05)
		eq(me:data().Gems, 5 + PACK, "at once")
		eq(savedGems(world), 5)
		eq(#world.receipts[7], 1, "not saved yet, so Roblox has no answer yet")
		for _ = 1, 400 do
			if #world.receipts[7] == 0 then
				break
			end
			world:step(0.1)
		end
		eq(#world.receipts[7], 0)
		eq(savedGems(world), 5 + PACK, "saved before the answer")
		world:step(0.2)
		ok(me:sees("Thank you"))
		world:check()
	end
)

test(
	"ซื้อสองครั้งได้สองครั้ง แต่ใบเสร็จใบเดิมมาซ้ำได้ครั้งเดียว",
	function()
		local me, world, server = World.solo({ Gems = 0 })
		sell(me, server)
		server:buy(me, PRODUCT)
		server:buy(me, PRODUCT) -- ใบแรกยังไม่ได้คำตอบ จึงถูกส่งมาซ้ำด้วย
		world:step(60)
		eq(me:data().Gems, 2 * PACK)
		eq(#world.receipts[7], 0)
		world:check()
	end
)

test(
	"จ่ายแล้วออกเกมทันที: เข้าใหม่ได้ครั้งเดียว",
	function()
		local me, world, server = World.solo({ Gems = 0 })
		sell(me, server)
		server:buy(me, PRODUCT)
		server:leave(me)
		world:step(20)
		eq(savedGems(world), PACK)

		local other = world:server()
		sell(other)
		me = other:join({ UserId = 7, Name = "Me" })
		world:step(60)
		eq(me:data().Gems, PACK)
		eq(#world.receipts[7], 0)
		world:check()
	end
)

test(
	"เซิร์ฟเวอร์ล่มก่อนเซฟ: Gems หายไปกับเซิร์ฟเวอร์ แต่ใบเสร็จยังอยู่ เข้าใหม่จึงได้",
	function()
		local me, world, server = World.solo({ Gems = 3 })
		sell(me, server)
		world.ds = "down"
		server:buy(me, PRODUCT)
		world:step(5)
		eq(me:data().Gems, 3 + PACK)
		eq(#world.receipts[7], 1, "no answer while it is not saved")
		server:crash()
		world.ds = nil
		world:step(5)
		eq(savedGems(world), 3)

		local other = world:server()
		sell(other)
		me = other:join({ UserId = 7, Name = "Me" })
		world:step(200)
		eq(me:data().Gems, 3 + PACK)
		eq(#world.receipts[7], 0)
		world:check()
	end
)

test(
	"สินค้าที่ไม่รู้จัก: ไม่ตอบว่าส่งของแล้ว",
	function()
		local me, world, server = World.solo({ Gems = 0 })
		server:buy(me, 999)
		world:step(60)
		eq(#world.receipts[7], 1)
		eq(me:data().Gems, 0)
		ok(world:warned("999"))
		world:check()
	end
)

process.exit(testkit.run())
