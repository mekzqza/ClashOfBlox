--!strict
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local Packages = ReplicatedStorage:WaitForChild("Packages")
local Promise = require(Packages.Promise)

local Libs = ServerScriptService:FindFirstChild("Libs")
local Mail = require(script.Parent.Mail)
local guard = IdempotentGuard.new("PlayerDataService")
local ProfileService: any = nil

local MAX_RECEIPTS = 100 -- ใบเสร็จล่าสุดที่จำไว้ต่อคน

export type ResourceType = "Crystals" | "Aethers" | "Gems"

export type PlayerData = {
	_version: number,
	PlayerBuildings: { [string]: { number } },
	BuildingCount: number,
	Crystals: number,
	Aethers: number,
	Gems: number,
	Name: string, -- ชื่อล่าสุด ให้คนอื่นเห็นแม้เจ้าของออฟไลน์
	ClanId: string, -- "" = ไม่มีคลัน ดู ClanService
	Trophies: number,
	Raids: number, -- ไปตีจนจบมากี่ครั้ง รวมฐานของคอมพิวเตอร์
	ShieldUntil: number, -- ใครก็ตีไม่ได้จนถึงเวลานี้
	_Replays: { [string]: any }, -- key = Id ใน RaidLog
	RaidLog: { any }, -- ใครมาตีเราบ้าง ล่าสุดอยู่หน้า ดู Mail.Raid
	Level: number,
	Experience: number, -- ที่สะสมได้ใน Level ปัจจุบัน
	ObstacleAt: number,
	MapSkin: number,
	Troops: { { UnitEnum: number, DoneAt: number, IsGift: boolean?, Paid: number? } },
	Armies: { [string]: { [string]: number } },
	TroopLevels: { [string]: { Level: number, DoneAt: number } },
	HeroReadyAt: { [string]: number }, -- key = ชื่อฮีโร่; พักฟื้นเสร็จเมื่อไหร่
	Items: { [string]: { Level: number, On: string? } }, -- ดู ItemConfig
	Skills: { [string]: { Level: number, IsOn: boolean? } }, -- ดู SkillConfig
	Moonstones: number, -- ไว้สุ่มสกิล ห้ามขาย ดู SkillConfig.ROLL_PRICE
	Daily: { Claimed: number, Day: number }, -- ของขวัญรายวัน ดู DailyConfig
}

-- เปลี่ยนรูปร่างของเซฟเก่า: ฟังก์ชันที่ n พาเซฟจากรุ่น n ไปรุ่น n + 1
-- แค่เพิ่ม field ใหม่ไม่ต้องเขียน (Reconcile เติมค่าเริ่มต้นให้)
-- ตัวที่ปล่อยให้ผู้เล่นใช้แล้วห้ามแก้หรือลบ ให้ต่อท้ายเท่านั้น
local MIGRATIONS: { (data: any) -> () } = {
	function(data)
		data.BuilderHutSlot = nil -- ตอนนี้นับช่างจากตึก ดู BaseStats.Builders
		if (data.Trophies or 0) > 0 then
			data.Raids = math.max(data.Raids or 0, 1) -- เคยไปตีมาแล้ว บทเรียนไม่ต้องสอนซ้ำ
		end
	end,
	function(data)
		data.Moonstones, data.Orbs = data.Orbs or data.Moonstones, nil -- เปลี่ยนชื่อ
	end,
}

-- nil = เซฟมาจากเกมรุ่นใหม่กว่าเซิร์ฟเวอร์นี้ อ่านไม่เข้าใจ ห้ามแตะ
local function migrate(data: any): any?
	for version = data._version or 1, #MIGRATIONS do
		MIGRATIONS[version](data)
		data._version = version + 1
	end
	return if (data._version or 1) > #MIGRATIONS + 1 then nil else data
end

-- key ซ้อนได้ เช่น "PlayerBuildings.n5"
local function write(data: any, key: string, value: any)
	local keys = string.split(key, ".")
	local target: any = data
	for i = 1, #keys - 1 do
		if type(target[keys[i]]) ~= "table" then
			target[keys[i]] = {}
		end
		target = target[keys[i]]
	end
	target[keys[#keys]] = value
end

local PlayerDataService = {}
PlayerDataService.__index = PlayerDataService
function PlayerDataService.new()
	local self = setmetatable({}, PlayerDataService)
	self._DATA_VERSION = #MIGRATIONS + 1
	self._PROFILE_STORE_NAME = "COB_PlayerData_v1"
	self._DEFAULT_DATA = {
		_version = self._DATA_VERSION,
		PlayerBuildings = {
			["n1"] = {
				18, -- GridX
				24, -- GridY
				7, -- BuildingTypeEnum
				1, -- BuildingLevel
				0, -- EndTime
				0, -- LastCollectedTime
			},
			["n2"] = {
				23,
				20,
				1,
				1,
				0,
				0,
			},
			["n3"] = {
				29,
				23,
				5,
				1,
				0,
				0,
			},
			["n4"] = {
				26,
				26,
				10,
				1,
				0,
				1, -- นานมาแล้ว: เหมืองแรกเต็มตั้งแต่เข้าเกม บทเรียนขั้นแรกคือเก็บมัน (TutorialVisualize)
			},
		},
		BuildingCount = 4,
		-- ทุนตั้งต้น พอสร้างได้ราว 3 หลังต่อชนิดทรัพยากร
		Crystals = 500,
		Aethers = 500,
		Gems = 50, -- พอให้ลองกดเสร็จทันทีได้หลายครั้ง
		Name = "",
		ClanId = "",
		Trophies = 0,
		Raids = 0,
		ShieldUntil = 0,
		RaidLog = {},
		_Replays = {},
		Level = 1,
		Experience = 0,
		ObstacleAt = 0, -- เวลาที่ต้นไม้/หินงอกล่าสุด; 0 = ยังไม่เคย จะได้มาครบชุดทันที
		MapSkin = 1, --1 = Default, 2 = Desert, 3 = Snow, 4 = Lava
		Troops = {},
		Armies = {}, -- "a1" ถึง "a3" → Army.SavedArmy
		TroopLevels = {}, -- ชนิดที่ไม่มีในนี้ = level 1
		HeroReadyAt = {}, -- ไม่มีในนี้ = พร้อมรบ
		Items = {},
		Skills = {}, -- สกิลของฮีโร่ที่ไม่มีในนี้ = level 1
		Moonstones = 0,
		Daily = { Claimed = 0, Day = 0 },
	} :: PlayerData
	self._ProfileStore = nil
	self._Profiles = {} :: { [number]: any }
	self._LoadingPlayers = {} :: { [number]: boolean }
	self._profileReadyCallbacks = {} :: { [number]: { (boolean) -> () } }
	self._VALIDATION_RULES = {
		Crystals = { type = "number", min = 0, max = 99999999 },
		Aethers = { type = "number", min = 0, max = 99999999 },
		Gems = { type = "number", min = 0, max = 99999999 },
		Trophies = { type = "number", min = 0, max = 99999999 },
		Moonstones = { type = "number", min = 0, max = 99999999 },
		Raids = { type = "number", min = 0, max = 99999999 },
		ShieldUntil = { type = "number", min = 0, max = math.huge },
		Level = { type = "number", min = 1, max = 100 },
		Experience = { type = "number", min = 0, max = 99999999 },
	} :: { [string]: { type: string, min: number?, max: number? } }
	return self
end

function PlayerDataService:_validateValue(
	key: string,
	value: any
): { valid: boolean, clampedValue: any?, reason: string? }
	local rule = self._VALIDATION_RULES[key]
	if not rule then
		return { valid = true }
	end

	if type(value) ~= rule.type then
		return { valid = false, reason = `Expected {rule.type}, got {type(value)}` }
	end

	if rule.type == "number" then
		local num = value :: number
		local clamped = num
		if rule.min and num < rule.min then
			clamped = rule.min
		end
		if rule.max and num > rule.max then
			clamped = rule.max
		end
		if clamped ~= num then
			return { valid = true, clampedValue = clamped, reason = `Value clamped from {num} to {clamped}` }
		end
	end

	return { valid = true }
end

function PlayerDataService:_deepClone(original: any): any
	if type(original) ~= "table" then
		return original
	end
	local copy = {}
	for key, value in pairs(original) do
		copy[self:_deepClone(key)] = self:_deepClone(value)
	end
	return copy
end

function PlayerDataService:_loadPlayerProfile(player: Player)
	local userId = player.UserId
	local profileKey = `Player_{userId}`

	if self._LoadingPlayers[userId] or self._Profiles[userId] then
		return
	end

	self._LoadingPlayers[userId] = true

	local profile: any = self._ProfileStore:LoadProfileAsync(profileKey, "ForceLoad")

	if not player or not player.Parent then
		if profile then
			profile:Release()
		end
		self._LoadingPlayers[userId] = nil
		return
	end

	if not profile then
		self._LoadingPlayers[userId] = nil
		warn(`[PlayerDataService] ❌ Failed to load profile for {player.Name}`)
		player:Kick("Failed to load your data. Please rejoin.")
		return
	end

	-- ทำกับสำเนา: พังกลางทาง เซฟเดิมต้องไม่เปลี่ยน
	local ok, data = pcall(migrate, self:_deepClone(profile.Data))
	if not ok or not data then
		self._LoadingPlayers[userId] = nil
		profile:Release()
		warn(`[PlayerDataService] ❌ Could not open the save of {player.Name}: {data or "made by a newer version"}`)
		player:Kick(
			if ok
				then "This server is out of date. Please join another one."
				else "Failed to load your data. Please rejoin."
		)
		return
	end
	profile.Data = data
	profile:AddUserId(userId)
	profile:Reconcile()

	profile:ListenToRelease(function()
		self._Profiles[userId] = nil
		if player and player.Parent then
			player:Kick("Your data session ended. Please rejoin.")
		end
	end)

	profile.Data.Name = player.Name
	self._Profiles[userId] = profile
	self._LoadingPlayers[userId] = nil

	self:_openMailbox(player, profile)
	self:_answerWaiting(userId, true)

	print(`[PlayerDataService] ✅ Profile loaded for {player.Name}`)
end

function PlayerDataService:_releasePlayerProfile(player: Player)
	local userId = player.UserId
	local profile = self._Profiles[userId]

	if profile then
		profile:Release()
	end

	self._LoadingPlayers[userId] = nil
	self:_answerWaiting(userId, false)
end

function PlayerDataService:GetProfile(player: Player): any?
	return self._Profiles[player.UserId]
end

function PlayerDataService:IsDataLoaded(player: Player): boolean
	return self._Profiles[player.UserId] ~= nil
end

-- Promise ที่สำเร็จเมื่อเซฟพร้อม และ reject เมื่อผู้เล่นออกไปก่อน
-- ไม่มีเวลาจำกัด: เซฟที่ค้างอยู่กับเซิร์ฟเวอร์ก่อนหน้าใช้เวลาได้ถึงสองนาที เลิกรอก่อน = จอว่างไปตลอด
function PlayerDataService:WaitForData(player: Player): any
	if self:IsDataLoaded(player) then
		return Promise.resolve(true)
	end

	local callbacks = self._profileReadyCallbacks[player.UserId] or {}
	self._profileReadyCallbacks[player.UserId] = callbacks
	return Promise.new(function(resolve, reject)
		table.insert(callbacks, function(isLoaded: boolean)
			if isLoaded then
				resolve(true)
			else
				reject(`{player.Name} left before the save was loaded`)
			end
		end)
	end)
end

function PlayerDataService:_answerWaiting(userId: number, isLoaded: boolean)
	local callbacks: { (boolean) -> () } = self._profileReadyCallbacks[userId] or {}
	self._profileReadyCallbacks[userId] = nil
	for _, callback in callbacks do
		task.spawn(callback, isLoaded)
	end
end

function PlayerDataService:Get(player: Player, key: string): any?
	local profile = self._Profiles[player.UserId]
	if not profile then
		return nil
	end

	local keys = string.split(key, ".")
	local value: any = profile.Data
	for _, k in ipairs(keys) do
		if type(value) ~= "table" then
			return nil
		end
		value = value[k]
	end
	return value
end

function PlayerDataService:GetAll(player: Player): PlayerData?
	local profile = self._Profiles[player.UserId]
	if not profile then
		return nil
	end
	return self:_deepClone(profile.Data)
end

-- เซฟส่วนที่ส่งให้เจ้าของเห็นได้: ทุก field ยกเว้นชื่อที่ขึ้นต้นด้วย _ (ใช้ภายใน server)
function PlayerDataService:GetPublic(player: Player): { [string]: any }?
	local save: any = self:GetAll(player)
	if not save then
		return nil
	end
	for key in save do
		if string.sub(key, 1, 1) == "_" then
			save[key] = nil
		end
	end
	return save
end

-- อ่านอย่างเดียว ใช้กับผู้เล่นที่ออฟไลน์หรืออยู่เซิร์ฟเวอร์อื่นได้ (yield, error ถ้า DataStore ล่ม); nil = ไม่มีเซฟ
-- ไม่ใช้ ViewProfileAsync: มันเข้าคิวเดียวกับการเซฟของคนนั้น (รอ 7 วินาทีต่อครั้ง)
-- และถ้าโดน timeout ระหว่างรอ คิวจะค้างถาวร พอเจ้าของเข้าเซิร์ฟเวอร์นี้จะโหลดเซฟไม่ได้
function PlayerDataService:ViewData(userId: number): PlayerData?
	local profile = self._Profiles[userId]
	if profile then
		return self:_deepClone(profile.Data)
	end
	local saved = DataStoreService:GetDataStore(self._PROFILE_STORE_NAME):GetAsync(`Player_{userId}`)
	local data = if saved and saved.Data then migrate(saved.Data) else nil
	if not data then
		return nil
	end
	-- จดหมายที่เจ้าของยังไม่ได้เปิด นับว่าเกิดขึ้นแล้ว; ProfileService เก็บเป็น { id, version, isLocked, letter }
	local pending = if saved.GlobalUpdates then saved.GlobalUpdates[2] else {}
	for _, update in pending do
		local letter = update[4]
		if Mail[letter.Kind] then
			for key, value in Mail[letter.Kind](data, letter) do
				write(data, key, value)
			end
		end
	end
	return data
end

-- ── จดหมาย: เปลี่ยนเซฟของคนที่ไม่ได้อยู่เซิร์ฟเวอร์นี้ ดูชนิดใน Mail.luau ───

-- yield; false = ส่งไม่ได้
function PlayerDataService:SendMail(userId: number, letter: any): boolean
	for _, player in Players:GetPlayers() do
		local profile = self._Profiles[userId]
		if player.UserId == userId and profile and profile:IsActive() then
			self:_applyLetter(player, letter)
			return true
		end
	end
	local ok, updates = pcall(function()
		return self._ProfileStore:GlobalUpdateProfileAsync(`Player_{userId}`, function(globalUpdates)
			globalUpdates:AddActiveUpdate(letter)
		end)
	end)
	return ok and updates ~= nil
end

function PlayerDataService:_applyLetter(player: Player, letter: any)
	for key, value in Mail[letter.Kind](self._Profiles[player.UserId].Data, letter) do
		self:Set(player, key, value)
	end
end

-- ProfileService: จดหมายใหม่ต้องล็อกก่อน เซฟหนึ่งครั้ง แล้วจึงเปิดได้
-- การเปลี่ยนแปลงกับการลบจดหมายลงเซฟพร้อมกัน จดหมายหนึ่งฉบับจึงมีผลครั้งเดียวเสมอ
function PlayerDataService:_openMailbox(player: Player, profile: any)
	local mailbox = profile.GlobalUpdates
	local function open(id: number, letter: any)
		-- ชนิดที่ไม่รู้จัก: มาจากเซิร์ฟเวอร์ที่ใหม่กว่า เก็บไว้ให้เวอร์ชันหน้าเปิด
		if Mail[letter.Kind] then
			self:_applyLetter(player, letter)
			mailbox:ClearLockedUpdate(id)
		end
	end
	local function lock(id: number)
		mailbox:LockActiveUpdate(id)
		profile:Save() -- ไม่ต้องรอเซฟอัตโนมัติ; เรียกซ้ำระหว่างรอคิวไม่มีผล
	end

	mailbox:ListenToNewLockedUpdate(open)
	mailbox:ListenToNewActiveUpdate(lock)
	for _, update in mailbox:GetLockedUpdates() do
		open(update[1], update[2])
	end
	for _, update in mailbox:GetActiveUpdates() do
		lock(update[1])
	end
end

function PlayerDataService:Set(player: Player, key: string, value: any, sendToclient: boolean?): boolean
	local profile = self._Profiles[player.UserId]
	if not profile or not profile:IsActive() then
		return false
	end

	local validation = self:_validateValue(key, value)
	if not validation.valid then
		return false
	end

	local finalValue = validation.clampedValue or value
	write(profile.Data, key, finalValue)

	local send = if sendToclient ~= nil then sendToclient else true
	if not send then
		return true
	end

	-- key ซ้อน เช่น "PlayerBuildings.n5" ส่งเฉพาะชิ้นที่เปลี่ยน; Value = nil คือถูกลบ
	if string.sub(key, 1, 1) ~= "_" then
		EventBus:Emit(Events.S2C_PLAYER_DATA_UPDATE, { Player = player, Key = key, Value = finalValue })
	end
	return true
end

-- จ่ายได้ = หักแล้วคืน true; ไม่พอ = ไม่หักและบอกผู้เล่น
function PlayerDataService:Spend(player: Player, resource: string, amount: number): boolean
	local balance = self:Get(player, resource)
	if type(balance) ~= "number" or balance < amount then
		EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = `Not enough {resource}` })
		return false
	end
	return self:Set(player, resource, balance - amount)
end

function PlayerDataService:Increment(
	player: Player,
	key: string,
	amount: number,
	sendToclient: boolean?
): (boolean, number?)
	local currentValue = self:Get(player, key)
	if type(currentValue) ~= "number" then
		return false, nil
	end
	local newValue = currentValue + amount

	local success = self:Set(player, key, newValue, sendToclient)
	return success, success and newValue or nil
end

-- ของที่จ่ายด้วยเงินจริง: เรียกซ้ำด้วย id เดิมกี่ครั้งก็เพิ่มให้ครั้งเดียว
-- MetaTags ลงเซฟพร้อมกับ Data ในคำสั่งเดียว id กับของจึงอยู่ครบทั้งคู่หรือหายทั้งคู่เสมอ
-- yield จนลง DataStore แล้วจริงๆ; false = เซฟปิดไปก่อนจะรู้ผล ให้ถามใหม่ครั้งหน้า
function PlayerDataService:GrantOnce(player: Player, id: string, key: string, amount: number): boolean
	local profile = self._Profiles[player.UserId]
	if not profile or not profile:IsActive() then
		return false
	end

	local tags = profile.MetaData.MetaTags
	tags.Receipts = tags.Receipts or {}
	if not table.find(tags.Receipts, id) then
		table.insert(tags.Receipts, id)
		if #tags.Receipts > MAX_RECEIPTS then
			table.remove(tags.Receipts, 1)
		end
		self:Increment(player, key, amount)
		profile:Save() -- ไม่ต้องรอเซฟอัตโนมัติ
	end

	while profile:IsActive() do
		if table.find(profile.MetaData.MetaTagsLatest.Receipts or {}, id) then
			return true
		end
		task.wait(0.5)
	end
	return false
end

function PlayerDataService:ResetAllData(player: Player): boolean
	local profile = self._Profiles[player.UserId]
	if not profile or not profile:IsActive() then
		return false
	end

	local newData = self:_deepClone(self._DEFAULT_DATA)
	newData._version = self._DATA_VERSION
	newData.Name = player.Name

	profile.Data = newData
	-- ส่งใหม่ทั้งก้อน หน้าจอจึงวาดใหม่หมดเหมือนเพิ่งเข้าเกม
	EventBus:Emit(Events.S2C_PLAYER_DATA_FIRST_LOAD, { Player = player, Data = self:GetPublic(player) })
	return true
end

function PlayerDataService:Init()
	if not guard:MarkInitialized() then
		return
	end

	local ok, result = pcall(require, Libs:WaitForChild("ProfileService"))
	if not ok then
		warn(`[PlayerDataService] ❌ ProfileService failed: {result}`)
		return
	end
	ProfileService = result

	self._ProfileStore = ProfileService.GetProfileStore(self._PROFILE_STORE_NAME, self._DEFAULT_DATA)
end

function PlayerDataService:Start()
	if not guard:MarkStarted() then
		return
	end

	if not self._ProfileStore then
		warn("[PlayerDataService] ⚠️ Cannot start - ProfileStore not available")
		return
	end

	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			self:_loadPlayerProfile(player)
		end)
	end

	Players.PlayerAdded:Connect(function(player: Player)
		self:_loadPlayerProfile(player)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		EventBus:Emit(Events.LOCAL_SAVE_CLOSING, player)
		self:_releasePlayerProfile(player)
	end)
end

return PlayerDataService
