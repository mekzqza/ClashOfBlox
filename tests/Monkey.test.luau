--!nonstrict
--[[
	ลิงเล่นเกม: สามคนบนสองเซิร์ฟเวอร์ กดปุ่ม ลาก วางตึก ตีกัน ออกแล้วเข้าใหม่ แบบสุ่ม แล้วตรวจกฎที่ต้องจริงเสมอ
	หาบั๊กที่เกิดเมื่อหลายระบบทำงานพร้อมกัน ซึ่งเทสอื่นไม่ได้นึกถึง; seed เดิม = เล่นเหมือนเดิมทุกครั้ง
		lune run tests/Monkey.test.luau                  -- seed ประจำ
		lune run tests/Monkey.test.luau 100 119          -- ลอง seed 100 ถึง 119
]]
local process = require("@lune/process")
local testkit = require("./testkit")
local World = require("./world")
local test, eq, ok = testkit.test, testkit.eq, testkit.ok

local ROUNDS, ACTIONS = 12, 12 -- ตรวจทุกอย่างหลังแต่ละรอบ; การกระทำต่อรอบของแต่ละคน
local CHEATER = 3 -- คนเดียวที่ส่งข้อความปลอมด้วย

-- ชื่อปุ่ม จอที่ปุ่มอยู่ และชื่อหน้าต่างที่มันเปิด
local WINDOWS = {
	{ "Army", "Menu", "Your Army" },
	{ "Army", "Menu", "Your Army" },
	{ "Raid log", "Menu", "Raid log" },
	{ "Clan", "Menu", "Clan" },
	{ "Clan", "Menu", "Clan" },
	{ "BuildingShop", "Menu", "Shop" },
	{ "Bag", "Menu", "Your Bag" },
	{ "BuyGems", "Money", "Gems" },
	{ "Daily", "Menu", "Daily rewards" },
}

local function randomizer(seed: number)
	return function(low: number, high: number): number
		seed = seed * 16807 % 2147483647
		return low + seed // 7 % (high - low + 1)
	end
end

-- ข้อความที่ผ่าน Zap ได้ แต่เนื้อหามั่ว; items, skills = ชื่อที่มีจริงทั้งหมด บวก "junk"
local function forgery(int, one, items, skills): (string, any)
	local spot = { Gridx = int(0, 60), Gridz = int(0, 60) }
	local ids = one({ {}, { `n{int(1, 12)}` }, { `n{int(1, 12)}`, `n{int(1, 12)}`, "junk" } })
	local messages = {
		C2S_CLIENT_READY = {},
		C2S_PLAYER_REQUEST_PLACE = {
			Gridx = spot.Gridx,
			Gridz = spot.Gridz,
			BuildingEnum = one({ 17, int(0, 60) }),
			ToX = one({ spot.Gridx, int(0, 60) }),
			ToZ = one({ spot.Gridz, int(0, 60) }),
		},
		C2S_UPDATE_BUILDING_POSITION = {
			BuildingId = `n{int(1, 12)}`,
			Gridx = spot.Gridx,
			Gridz = spot.Gridz,
			Others = ids,
			IsTurned = int(1, 2) == 1,
		},
		C2S_BUILDING_ACTION = {
			BuildingId = `n{int(1, 12)}`,
			Action = one({ "Upgrade", "FinishNow", "Clear" }),
			Others = ids,
		},
		C2S_PLAYER_CLICK_COLLECTOR = {
			CollectorType = one({ "CrystalCollector", "AetherCollector", "GemCollector", "Nothing" }),
		},
		C2S_TROOP_ACTION = {
			UnitEnum = int(0, 20),
			Action = one({ "Train", "Upgrade", "FinishNow", "Recover", "Cancel", "Dismiss" }),
		},
		C2S_ARMY_ACTION = { Slot = int(0, 4), Action = one({ "Save", "Train" }) },
		C2S_RAID_LOG_ACTION = { Id = "junk", Action = one({ "Replay", "Revenge" }) },
		C2S_REQUEST_LEADERBOARD = {},
		C2S_COLLECT_DAILY = {},
		C2S_REQUEST_FINDING_RAID = {},
		C2S_RAID_TARGET_ARRIVED = {},
		C2S_DEPLOY_TROOP = {
			UnitEnum = int(0, 20),
			Gridx = spot.Gridx,
			Gridz = spot.Gridz,
			Tick = int(0, 1300),
		},
		C2S_RAID_ENDED = { Tick = int(0, 1300) },
		C2S_USE_SKILL = { Skill = one(skills), Tick = int(0, 1300) },
		C2S_SKILL_ACTION = { Skill = one(skills), Action = one({ "Roll", "Upgrade", "Carry" }) },
		C2S_WEAR_ITEM = { Item = one(items), UnitEnum = int(0, 20) },
		C2S_REQUEST_TOP_CLANS = {},
		C2S_CLAN_ACTION = {
			Action = one({
				"Search",
				"Create",
				"Join",
				"Leave",
				"Kick",
				"Promote",
				"Demote",
				"MakeLeader",
				"Say",
				"AskTroops",
				"Give",
			}),
			Text = one({ "Bears", "Foxes", "x" }),
			UserId = int(0, 5),
			Number = int(0, 12),
			Count = int(0, 5),
		},
		C2S_WAR_ACTION = { Action = one({ "Show", "Start", "Attack", "Collect" }), UserId = int(0, 5) },
		C2S_BUY_WITH_GEMS = { Offer = one({ "Crystals", "Aethers", "Shield" }) },
	}
	local names = {}
	for name in messages do
		table.insert(names, name)
	end
	table.sort(names)
	local name = one(names)
	return name, messages[name]
end

local function play(seed: number)
	local int = randomizer(seed)
	local function one(list)
		return list[int(1, #list)]
	end
	local world = World.new({
		seed = seed,
		latency = int(2, 30) / 100,
		storeDelay = int(0, 15) / 10,
		frame = if int(1, 2) == 1
			then nil
			else function() -- เครื่องช้าเร็วไม่สม่ำเสมอ
				return one({ 1 / 60, 1 / 30, 1 / 10, 1 / 4 })
			end,
	})
	local servers = { world:server({ zones = 3 }), world:server({ zones = 3 }) }
	local hasCrashed = false
	local shared = servers[1].side.h
	local BaseStats = shared:require("ReplicatedStorage.Shared.BaseStats")
	local BuildingConfig = shared:require("ReplicatedStorage.Shared.BuildingConfig")
	local ClanConfig = shared:require("ReplicatedStorage.Shared.ClanConfig")
	local GameEnum = shared:require("ReplicatedStorage.Shared.GameEnum")
	local RaidConfig = shared:require("ReplicatedStorage.Shared.RaidConfig")
	local TownHallConfig = shared:require("ReplicatedStorage.Shared.TownHallConfig")
	local Army = shared:require("ReplicatedStorage.Shared.Army")
	local ItemConfig = shared:require("ReplicatedStorage.Shared.ItemConfig")
	local SkillConfig = shared:require("ReplicatedStorage.Shared.SkillConfig")
	local itemNames, skillNames = table.clone(ItemConfig.ALL), table.clone(SkillConfig.ALL)
	table.insert(itemNames, "junk")
	table.insert(skillNames, "junk")

	local function base()
		local nexus = int(1, 5)
		local items, skills = {}, {}
		for _, name in ItemConfig.ALL do
			if int(1, 2) == 1 then
				items[name] = { Level = int(1, ItemConfig.MAX_LEVEL) }
			end
		end
		for _, name in SkillConfig.ALL do
			if int(1, 2) == 1 then
				skills[name] = { Level = int(1, SkillConfig.MAX_LEVEL) }
			end
		end
		local troops = World.army(5, 2, 1)
		table.insert(troops, { UnitEnum = 18, DoneAt = 0 }) -- Witch: เรียกพวกมาเพิ่มระหว่างรบ
		return {
			PlayerBuildings = {
				n1 = { 18, 24, 7, nexus, 0, 0 },
				n2 = { 23, 20, 1, nexus, 0, 0 },
				n5 = { 5, 5, 6, nexus, 0, 0 },
				n6 = { 12, 12, 9, 1, 0, 0 },
				n7 = { 35, 30, 2, 1, 0, 0 },
			},
			BuildingCount = 7,
			Crystals = int(0, 2000),
			Aethers = int(0, 2000),
			Gems = int(0, 300),
			Trophies = int(0, 300),
			Raids = int(0, 9), -- ต่ำกว่า 3 = มือใหม่
			ShieldUntil = if seed % 3 == 0 then 2e9 else 0, -- หนึ่งในสามเกม ทุกคนมีโล่: มีแต่ฐานของคอมพิวเตอร์ให้ตี
			ObstacleAt = 0,
			Troops = troops,
			Items = items,
			Skills = skills,
			Moonstones = int(0, 9),
		}
	end
	for userId = 1, 3 do
		world:save(userId, base())
	end
	if seed % 2 == 0 then -- ครึ่งหนึ่งเริ่มมาพร้อมสองคลันที่ลงชื่อหาคู่ทำสงครามไว้แล้ว
		local function member(userId: number, role: string)
			return { Name = `P{userId}`, Role = role, Trophies = 0, JoinedAt = userId, Donated = 0 }
		end
		world.stores.COB_Clans_v1 = {
			Bears = {
				Id = "Bears",
				Version = 1,
				Members = { ["1"] = member(1, "Leader"), ["2"] = member(2, "Member") },
				Log = {},
			},
			Foxes = { Id = "Foxes", Version = 1, Members = { ["3"] = member(3, "Leader") }, Log = {} },
		}
		for userId, clanId in { "Bears", "Bears", "Foxes" } do
			world:saved(userId).ClanId = clanId
		end
		local waiting = { Trophies = 0, Since = world:time() }
		world.stores.COB_Wars_v1 = { List = { Count = 0, Clans = { Bears = waiting, Foxes = World.copy(waiting) } } }
	end
	for userId = 11, 14 do
		world:rival(userId, base())
	end

	local log = {} -- การกระทำล่าสุด ไว้ดูตอนพัง
	local function note(text: string)
		table.insert(log, `{math.floor(world.now * 10) / 10}s {text}`)
		if #log > 30 then
			table.remove(log, 1)
		end
	end

	local people = {}
	local function join(userId: number)
		note(`P{userId} joins`)
		-- นาฬิกาเครื่องผู้เล่นเพี้ยนได้
		local me = one(servers):join({ UserId = userId, Name = `P{userId}` }, { skew = one({ 0, 0, -90, 45 }) })
		me.id, me.ended = userId, me:record("LOCAL_RAID_ENDED")
		me.compared = 0
		people[userId] = me
		for _ = 1, 200 do -- เซิร์ฟเวอร์เดิมอาจยังเซฟไม่เสร็จ หรือล่มไปโดยไม่ได้ปล่อยเซฟ
			if me:controller("PlayerDataController"):GetAll() then
				return
			end
			world:step(1)
		end
		error(`P{userId} never got their save`)
	end

	local function isHome(me): boolean
		return not me:controller("BattleController"):IsAway()
	end

	-- ── สิ่งที่ลิงทำได้ ───────────────────────────────────────────
	local actions
	actions = {
		function(me)
			local buttons = me:buttons(me:window()) -- หน้าต่างบังปุ่มที่อยู่ข้างหลัง
			if #buttons == 0 then
				return
			end
			local button = one(buttons)
			note(`P{me.id} presses {button.Name} "{me:read(button)}"`)
			me:_click(button)
		end,
		function(me)
			local x, z = int(0, 49), int(0, 49)
			note(`P{me.id} taps {x},{z}`)
			me:tap(x, z, one({ "MouseButton1", "Touch" }))
		end,
		function(me)
			local finger = me:hold(one({ "MouseButton1", "Touch" }), int(0, 200), int(0, 200))
			world:step(int(0, 5) / 10)
			finger:moveTo(int(0, 200), int(0, 200))
			world:step(0.1)
			note(`P{me.id} drags`)
			finger:up(int(1, 5) == 1)
		end,
		function(me)
			local ids = {}
			for buildingId, building in me:controller("BuildingStore"):GetBuildings() do
				if building.BuildingModel and building.BuildingModel.Parent then
					table.insert(ids, buildingId)
				end
			end
			table.sort(ids)
			if #ids > 0 and isHome(me) then
				local buildingId = one(ids)
				note(`P{me.id} clicks {buildingId}`)
				me:clickBuilding(buildingId)
			end
		end,
		function(me)
			if isHome(me) then
				local kind = GameEnum:GetBuildingTypeById(int(1, GameEnum.BUILDINGS))
				local x, z = int(0, 47), int(0, 47)
				note(`P{me.id} places {kind} at {x},{z}`)
				me:place(kind, x, z)
			end
		end,
		function(me)
			if isHome(me) then
				note(`P{me.id} raids`)
				me:press("RaidButton")
				if me:sees("Attack!") then -- ไม่มีทหารเลย = เปิดหน้าฝึกแทน
					me:press("Attack!")
				end
				world:step(int(0, 60) / 10)
			end
			for _ = 1, int(1, 6) do
				local cards = me:controller("InraidController")._cards
				if #cards == 0 or isHome(me) then
					break
				end
				local card, x, z = one(cards), int(0, 49), int(0, 49)
				if card.Skill then
					note(`P{me.id} uses {card.Skill}`)
					me:_click(card.Button)
				else
					note(`P{me.id} drops {card.UnitEnum} at {x},{z}`)
					me:deploy(card.UnitEnum, x, z)
				end
				world:step(int(0, 10) / 10)
			end
		end,
		function(me)
			local boxes = {}
			for _, element in me.gui:GetDescendants() do
				if element:IsA("TextBox") then
					table.insert(boxes, element.PlaceholderText)
				end
			end
			if #boxes > 0 then
				local hint, text = one(boxes), one({ "Bears", "foxes", "!" })
				note(`P{me.id} types {text} in {hint}`)
				pcall(me.type, me, hint, text) -- ช่องซ่อนอยู่ก็พิมพ์ไม่ได้
			end
		end,
		function(me)
			if me.id == CHEATER then
				local name, payload = forgery(int, one, itemNames, skillNames)
				note(`P{me.id} forges {name}`)
				me:forge(name, payload)
			end
		end,
		function(me)
			local label, screen, title = table.unpack(one(WINDOWS))
			local window = me.gui:FindFirstChild(title)
			if not isHome(me) or not me.gui[screen].Enabled then
				return
			elseif not window.Enabled then
				me:press(label, screen)
			end
			for _ = 1, int(1, 5) do
				world:step(int(1, 25) / 10)
				local buttons = me:buttons(window)
				if #buttons > 0 then
					local button = one(buttons)
					note(`P{me.id} presses {button.Name} "{me:read(button)}" in {title}`)
					me:_click(button)
				end
			end
		end,
		function()
			for _, me in people do
				if not isHome(me) or me:match() and not me:match().EndTick then
					return
				end
			end
			local hours = int(1, 30)
			note(`{hours} hours pass`)
			world:skip(hours * 3600)
			world:step(1)
		end,
		function()
			local seconds = if int(1, 6) == 1 then int(10, 60) else int(1, 30) / 10
			note(`{seconds}s pass`)
			world:step(seconds)
		end,
		function(me)
			if int(1, 6) == 1 then
				note(`P{me.id} leaves`)
				me.server:leave(me)
				world:step(int(0, 20) / 10)
				join(me.id)
			end
		end,
		function()
			if int(1, 10) == 1 then
				local index = int(1, #servers)
				local old = servers[index]
				note(`server {index} crashes`)
				old:crash()
				hasCrashed = true
				servers[index] = world:server({ zones = 3 })
				for userId = 1, 3 do
					if people[userId].server == old then
						join(userId)
					end
				end
			end
		end,
		function()
			if int(1, 10) == 1 then
				note("DataStore is down")
				world.ds = "down"
				world:step(int(1, 40) / 10)
				world.ds = nil
			end
		end,
	}
	-- กดปุ่มบ่อยที่สุด: เกือบทุกอย่างในเกมเริ่มจากปุ่ม
	for _ = 1, 8 do
		table.insert(actions, actions[1])
	end

	-- ── กฎที่ต้องจริงเสมอ ─────────────────────────────────────────
	-- ทุกช่องที่สองก้อนไม่ตรงกัน; "" = เหมือนกัน
	local function difference(a, b, path: string): string
		if type(a) ~= "table" or type(b) ~= "table" then
			return if a == b then "" else `{path}: {a} / {b}; `
		end
		local found, keys = "", table.clone(a)
		for key in b do
			keys[key] = true
		end
		for key in keys do
			found ..= difference(a[key], b[key], `{path}.{key}`)
		end
		return found
	end

	local function inspect(me)
		local save = me:data()
		local buildings = save.PlayerBuildings
		for _, key in { "Crystals", "Aethers", "Gems", "Trophies" } do
			ok(save[key] >= 0 and save[key] % 1 == 0, `{key} is {save[key]}`)
		end
		for resource, space in BaseStats.Storage(buildings) do
			ok(save[resource] <= space, `{resource}: {save[resource]} in a storage of {space}`)
		end

		ok(BaseStats.BusyBuilders(buildings) <= BaseStats.Builders(buildings), "more jobs than builders")
		local taken, nexus = {}, BaseStats.LevelOf(buildings, "Nexus")
		for buildingId, record in buildings do
			local kind = GameEnum:GetBuildingTypeById(record[3])
			if BuildingConfig:GetCategoryByEnum(record[3]) ~= "Obstacle" then
				ok(BaseStats.Count(buildings, kind) <= TownHallConfig.MaxCount(kind, nexus), `too many {kind}`)
			end
			local size = BuildingConfig:GetBuildingDimensionByEnum(record[3])
			for x = record[1], record[1] + size.Length - 1 do
				for z = record[2], record[2] + size.Width - 1 do
					ok(x >= 0 and x < 50 and z >= 0 and z < 50, `{kind} is outside`)
					eq(taken[`{x},{z}`], nil, `{buildingId} stands on another building`)
					taken[`{x},{z}`] = buildingId
				end
			end
		end

		local level = Army.LevelOf(save.TroopLevels, GameEnum:GetUnitTypeIdByName("Commander"), world:time())
		ok(SkillConfig.CountOn(save.Skills) <= SkillConfig.Slots(level), "carries too many skills")
		local worn = {}
		for name, item in save.Items do
			ok(item.Level <= ItemConfig.MAX_LEVEL, `{name} is level {item.Level}`)
			if item.On then
				local place = `{item.On}: {ItemConfig.SlotOf(item.On, name)}`
				eq(worn[place], nil, `two items in one place ({place})`)
				worn[place] = name
			end
		end

		local used = Army.Space(save.Troops)
		ok(used.Camp <= BaseStats.ArmySpace(buildings), "army is too big")
		ok(used.Gifts <= ClanConfig.GiftSpace(buildings), "too many gifts")
		-- เซิร์ฟเวอร์ล่มก่อนเซฟ: จำนวน raid ย้อนกลับได้ แต่บันทึกที่คนอื่นส่งมายังอยู่
		ok(hasCrashed or #save.RaidLog == 0 or not RaidConfig.IsBeginner(save.Raids), "somebody raided a beginner")
	end

	-- จอของผู้เล่นตรงกับ server (ให้เวลาข้อความที่ยังเดินทางอยู่)
	local function inSync(me)
		local wrong
		for _ = 1, 30 do
			local seen = table.clone(me:controller("PlayerDataController"):GetAll())
			local real = me.server:service("PlayerDataService"):GetPublic(me.player)
			local match = me:match()
			-- ทหารที่ใช้ไปแล้วส่งให้ทีเดียวตอนจบ raid; คนโกงที่ทิ้ง raid ไปเฉยๆ เห็นของเก่าค้างได้
			if me.id == CHEATER or match and not match.EndTick then
				seen.Troops = real.Troops
			end
			wrong = difference(seen, real, `P{me.id} sees / has`)
			if wrong == "" and isHome(me) then
				local onServer, onClient = me:bases()
				wrong = difference(onClient:split(" | "), onServer:split(" | "), `P{me.id} base on screen / real`)
			end
			if wrong == "" then
				break
			end
			world:step(0.1)
		end
		eq(wrong, "")

		local open = 0
		for _, screen in me.gui:GetChildren() do
			open += if screen.Enabled and screen:FindFirstChild("Dim", true) then 1 else 0
		end
		ok(open <= (if isHome(me) then 1 else 0), `{open} windows are open`)
		eq(me.gui.Menu.Enabled, isHome(me), "the menu is for home only")

		if isHome(me) then
			-- ตัวที่อยู่นอก pool มีแค่ฮีโร่กับทหารรอบกองไฟ: โมเดลจากการรบกลับเข้า pool ครบทุกตัว
			local awake, heroes = me:controller("UnitController")._awake, me:controller("HomeHeroController")._heroes
			local expected = Army.Guards(me:data().PlayerBuildings, me:data(), world:time())
			for _, guard in expected do
				local hero = heroes[guard.UnitEnum]
				ok(hero and awake[hero.Model], `P{me.id} has no hero at home`)
				ok(hero.Model:IsDescendantOf(me.map), "the hero is not in the world")
				local x, z = hero.Cell.GridX, hero.Cell.GridZ
				ok(me:controller("GridController"):CanPlaceAt(x, z, 1, 1), `the hero stands on something at {x},{z}`)
			end
			local campers = 0
			for _, camp in me:controller("CampTroopController")._camps do
				campers += #camp.Campers
				ok(#camp.Campers <= 8, "a camp has 8 mats")
			end
			local count = 0
			for _ in awake do
				count += 1
			end
			eq(count, #expected + campers, "models outside of the pool")
		end
	end

	-- raid ล่าสุดที่เพิ่งจบ: server คิดได้ผลเดียวกับที่เห็น; คนโกงส่งทหารที่จอไม่รู้จัก จึงไม่ต้องตรง
	local compared, onPlayers = 0, 0 -- ตรวจไปกี่ครั้ง และในนั้นตีคนจริงกี่ครั้ง
	local function compareRaid(me)
		local shown = me.ended[#me.ended]
		if me.compared == #me.ended then
			return
		end
		me.compared = #me.ended
		local match = me:match()
		if me.id == CHEATER or type(shown) ~= "table" or not match or not match.Result or not isHome(me) then
			return
		end
		local result = match.Result
		eq(
			`{result.Stars} stars {result.DestroyedPercent}% {result.Reason}`,
			`{shown.Stars} stars {shown.DestroyedPercent}% {shown.Reason}`,
			"raid result"
		)
		local target, raidsBefore = match.Target, me:data().Raids - 1
		ok(
			target.UserId == RaidConfig.COMPUTER or target.War or not RaidConfig.IsBeginner(raidsBefore),
			"a beginner met a real player"
		)
		onPlayers += if target.UserId == RaidConfig.COMPUTER then 0 else 1
	end

	local fine, problem = pcall(function()
		for userId = 1, 3 do
			join(userId)
		end
		for _ = 1, ROUNDS do
			for _ = 1, ACTIONS * 3 do
				local me = people[int(1, 3)]
				eq(me.kicked, nil, `P{me.id} was kicked`)
				local before = me.compared
				one(actions)(me)
				world:step(int(0, 5) / 10)
				world:check()
				for _, other in people do
					if #other.ended > other.compared then
						world:step(world.latency * 2 + 0.5)
						compareRaid(other)
						compared += 1
					end
				end
			end
			world:step(world.latency * 2 + 0.2)
			for _, me in people do
				inSync(me)
				inspect(me)
			end
		end

		-- ทุกคนออก: สิ่งที่อยู่ใน DataStore คือสิ่งที่เห็นล่าสุด และเข้าคลันตรงกันทั้งสองที่
		world:step(30)
		for userId, me in people do
			inspect(me)
			local last = World.copy(me:data())
			me.server:leave(me)
			world:step(20)
			eq(difference(world:saved(userId), last, "saved / last seen"), "", `save of P{userId}`)
		end
		for clanId, clan in world.stores.COB_Clans_v1 or {} do
			for userId in clan.Members do
				-- เซิร์ฟเวอร์ล่มระหว่างที่คลันจำแล้วแต่เซฟยังไม่ลง: ผู้เล่นกดเข้าคลันเดิมได้ใหม่
				ok(hasCrashed or world:saved(tonumber(userId)).ClanId == clanId, `P{userId} is not in {clanId}`)
			end
		end
		for userId = 1, 3 do
			local clanId = world:saved(userId).ClanId
			ok(clanId == "" or world.stores.COB_Clans_v1[clanId].Members[tostring(userId)], `P{userId} in {clanId}`)
		end
		world:check()
	end)
	if not fine then
		error(`seed {seed}: {problem}\n      {table.concat(log, "\n      ")}`, 0)
	end
	local reached = { `{compared} raids compared, {onPlayers} on real players` }
	local function count(name: string, list)
		local total = 0
		for _ in list or {} do
			total += 1
		end
		table.insert(reached, `{total} {name}`)
	end
	count("clans", world.stores.COB_Clans_v1)
	count("war records", world.stores.COB_Wars_v1)
	for userId = 1, 3 do
		count("raid log entries", world:saved(userId).RaidLog)
		count("buildings", world:saved(userId).PlayerBuildings)
		count("troop levels", world:saved(userId).TroopLevels)
	end
	return table.concat(reached, ", ")
end

local first, last = tonumber(process.args[1]) or 1, tonumber(process.args[2]) or 4
for seed = first, last do
	test(`monkeys play with seed {seed}`, function()
		print(`    {play(seed)}`)
	end)
end

process.exit(testkit.run())
