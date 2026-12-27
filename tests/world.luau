--!nonstrict
--[[
	โลกจำลองทั้งเกมนอก Studio: หลายเซิร์ฟเวอร์ หลายผู้เล่น ใช้นาฬิกาเดียวกัน
	------------------------------------------------------------------
	รันสคริปต์บูตจริง (Server.server.luau, Client.client.luau), Zap จริง และ ProfileService จริง
	ของปลอมมีแค่บริการของ Roblox: DataStore, RemoteEvent, Instance, เวลา

		local world = World.new()
		local server = world:server()
		local me = server:join({ UserId = 7, Name = "Me" })
		me:press("Open")
		world:step(5)
		testkit.ok(me:sees("Your Army"))
		world:check() -- ไม่มี error ค้างที่ไหนเลย
]]

local roblox = require("@lune/roblox")
local Harness = require("./harness")

local Vector3, Instance = roblox.Vector3, roblox.Instance

-- CFrame.lookAt ของ Lune กลับด้านแกน Z จึงคิดเองตามเอกสาร Roblox: LookVector = ไปหาเป้า
local CFrame = setmetatable({
	lookAt = function(from, to, up)
		local back = (from - to).Unit
		local right = (up or Vector3.yAxis):Cross(back).Unit
		return roblox.CFrame.fromMatrix(from, right, back:Cross(right), back)
	end,
}, { __index = roblox.CFrame })

local START_TIME = 1700000000
local ZONE_CELLS, CELL = 50, 4

-- Lune: แตะ Instance ที่ Destroy แล้ว = error, Roblox: อ่านได้และ Parent เป็น nil
-- เมธอดในตัวของ Lune ทับไม่ได้ จึงเปลี่ยนชื่อที่โค้ดเกมเรียกแทน
Harness.new():preload(function(source: string): string
	return (source:gsub(":Destroy%(%)", ":RobloxDestroy()"):gsub(":ClearAllChildren%(%)", ":RobloxClearChildren()"))
end)

local World = {}
World.__index = World
-- เลขของเกมจาก config จริง: เทสที่อ่านจากตรงนี้ไม่พังเมื่อปรับสมดุลเกม
local numbers = Harness.new()
World.BuildingConfig = numbers:require("ReplicatedStorage.Shared.BuildingConfig")
World.UnitConfig = numbers:require("ReplicatedStorage.Shared.UnitConfig")
World.ROOM = World.BuildingConfig:GetBuildingData("HeroCamp", 1).ArmySpace -- ที่ของทหารในเซฟใหม่
World.VIEW = roblox.Vector2.new(1280, 720) -- ขนาดจอของทุกคน
local Server = {}
Server.__index = Server
local Client = {}
Client.__index = Client

-- ── ข้อมูลที่ข้ามเครื่องหรือลง DataStore ─────────────────────────
-- Roblox ทำ key ผสม (ตัวเลขปนข้อความ) หรือ array ที่มีช่องว่างหายเงียบๆ → ที่นี่ให้ error แทน
local function plainCopy(value: any, path: string): any
	local kind = typeof(value)
	if kind == "function" or kind == "thread" then
		error(`{path}: ส่ง {kind} ไม่ได้`)
	end
	if kind == "number" and value ~= value then
		error(`{path}: NaN`)
	end
	if type(value) ~= "table" then
		return value
	end
	local copy, strings = {}, 0
	for key, item in value do
		if type(key) == "string" then
			strings += 1
		elseif type(key) ~= "number" then
			error(`{path}: key ชนิด {type(key)}`)
		end
		copy[key] = plainCopy(item, `{path}.{key}`)
	end
	local total = 0
	for _ in value do
		total += 1
	end
	if strings > 0 and strings < total then
		error(`{path}: key ตัวเลขปนข้อความ`)
	end
	if strings == 0 and #value ~= total then
		error(`{path}: array มีช่องว่าง`)
	end
	return copy
end
World.copy = function(value)
	return plainCopy(value, "copy")
end

-- กองทัพที่ฝึกเสร็จแล้ว เรียงจำนวนตาม UnitEnum
function World.army(...: number)
	local troops = {}
	for unitEnum, count in { ... } do
		for _ = 1, count do
			table.insert(troops, { UnitEnum = unitEnum, DoneAt = 0 })
		end
	end
	return troops
end

-- ── นาฬิกาและ task ───────────────────────────────────────────────
-- owner = task library ของเครื่องที่สั่ง: เครื่องที่ล่มไปแล้วไม่มีเธรดไหนตื่นอีก
function World:_push(owner, at: number, thread: thread, ...)
	self._seq += 1
	local entry = { owner = owner, at = at, seq = self._seq, thread = thread, args = table.pack(...) }
	local queue = self._queue
	local low, high = 1, #queue + 1
	while low < high do
		local mid = (low + high) // 2
		if queue[mid].at <= at then
			low = mid + 1
		else
			high = mid
		end
	end
	table.insert(queue, low, entry)
end

-- เลื่อนปฏิทิน (os.time) อย่างเดียว: งานที่เซฟเวลาเสร็จไว้เสร็จทันที ใช้แทน step เมื่อต้องรอเป็นชั่วโมง
function World:skip(seconds: number)
	self._skipped += seconds
end

function World:_wallTime(): number
	return START_TIME + self._skipped + self.now
end

function World:_resume(thread: thread, ...)
	if coroutine.status(thread) ~= "suspended" then
		return
	end
	local ok, err = coroutine.resume(thread, ...)
	if not ok then
		table.insert(self.errors, `{err}\n{debug.traceback(thread)}`)
	end
end

function World:_taskLibrary()
	local world = self
	local task = {}
	function task.spawn(fn, ...)
		local thread = if type(fn) == "thread" then fn else coroutine.create(fn)
		world:_resume(thread, ...)
		return thread
	end
	function task.defer(fn, ...)
		local thread = if type(fn) == "thread" then fn else coroutine.create(fn)
		world:_push(task, world.now, thread, ...)
		return thread
	end
	function task.delay(seconds, fn, ...)
		local thread = if type(fn) == "thread" then fn else coroutine.create(fn)
		world:_push(task, world.now + math.max(seconds or 0, world:frameTime()), thread, ...)
		return thread
	end
	function task.wait(seconds)
		-- ตื่นเร็วสุดคือเฟรมถัดไปเหมือน Roblox
		local delay = math.max(seconds or 0, world:frameTime())
		world:_push(task, world.now + delay, coroutine.running(), delay)
		return coroutine.yield()
	end
	function task.cancel(thread)
		assert(thread ~= coroutine.running(), "cannot cancel running thread")
		for index = #world._queue, 1, -1 do
			if world._queue[index].thread == thread then
				table.remove(world._queue, index)
			end
		end
		coroutine.close(thread)
	end
	return task
end

function World:frameTime(): number
	return if type(self.frame) == "function" then self.frame() else self.frame
end

-- เดินเวลาไป seconds วินาที
function World:step(seconds: number)
	local stop = self.now + seconds
	while self._queue[1] and self._queue[1].at <= stop do
		local entry = table.remove(self._queue, 1)
		self.now = math.max(self.now, entry.at)
		if not entry.owner.isDead then
			self:_resume(entry.thread, table.unpack(entry.args, 1, entry.args.n))
		end
	end
	self.now = stop
end

function World:time(): number
	return math.floor(self:_wallTime())
end

-- ไม่มี error จากเธรดไหน และไม่มี Promise ที่ล้มโดยไม่มีใครรับ
function World:check()
	if #self.errors > 0 then
		error(`{#self.errors} error(s), ตัวแรก: {self.errors[1]}`, 2)
	end
end

function World:warned(text: string): boolean
	for _, message in self.warnings do
		if message:find(text, 1, true) then
			return true
		end
	end
	return false
end

-- ── Signal ปลอมสำหรับ event ของ Roblox ───────────────────────────
local function newSignal(task)
	local signal = { listeners = {} }
	function signal:Connect(fn)
		local connection = { fn = fn, Connected = true }
		function connection:Disconnect()
			connection.Connected = false
			local index = table.find(signal.listeners, connection)
			if index then
				table.remove(signal.listeners, index)
			end
		end
		table.insert(signal.listeners, connection)
		return connection
	end
	function signal:Once(fn)
		local connection
		connection = signal:Connect(function(...)
			connection:Disconnect()
			fn(...)
		end)
		return connection
	end
	function signal:Wait()
		local thread = coroutine.running()
		signal:Once(function(...)
			task.spawn(thread, ...)
		end)
		return coroutine.yield()
	end
	function signal:Fire(...)
		for _, connection in table.clone(signal.listeners) do
			if connection.Connected then
				task.spawn(connection.fn, ...)
			end
		end
	end
	return signal
end

-- ── ความสามารถของ Instance ที่ Lune ไม่มี ────────────────────────
local instanceSignals = {} -- id ใน attribute → { owner, signal }; Clone พา attribute ติดไปด้วยจึงต้องเช็คเจ้าของ
local currentTask = nil
local function signalOf(instance, name: string)
	local attribute = `sig_{name}`
	local record = instanceSignals[instance:GetAttribute(attribute) or 0]
	if not record or record.owner ~= instance then
		record = { owner = instance, signal = newSignal(currentTask) }
		table.insert(instanceSignals, record)
		instance:SetAttribute(attribute, #instanceSignals)
	end
	return record.signal
end
for class, names in
	{
		GuiButton = { "Activated", "MouseButton1Click" },
		TextBox = { "FocusLost" },
		Sound = { "Ended", "AncestryChanged" },
		Folder = { "ChildAdded", "DescendantAdded" }, -- PlayerGui ปลอมเป็น Folder; Client เป็นคนยิงให้
	}
do
	for _, name in names do
		roblox.implementProperty(class, name, function(instance)
			return signalOf(instance, name)
		end, function() end)
	end
end
-- Lune ไม่รู้จัก property ที่ไม่ถูกบันทึกลงไฟล์
roblox.implementProperty("Motor6D", "Transform", function(motor)
	return motor:GetAttribute("Transform") or CFrame.new()
end, function(motor, value)
	motor:SetAttribute("Transform", value)
end)
local hearing: { (sound: any) -> () } = {} -- หูของผู้เล่นแต่ละคน
local implemented = {
	Instance = {
		WaitForChild = function(self, name)
			return self:FindFirstChild(name) or error(`ไม่มี {name} ใน {self:GetFullName()}`)
		end,
		GetPropertyChangedSignal = function(self, name)
			return signalOf(self, "changed_" .. name)
		end,
		RobloxDestroy = function(self)
			for _, child in self:GetChildren() do
				child:RobloxDestroy()
			end
			for name, id in self:GetAttributes() do
				local record = if name:sub(1, 4) == "sig_" then instanceSignals[id] else nil
				if record and record.owner == self then
					table.clear(record.signal.listeners)
				end
			end
			self.Parent = nil
		end,
		RobloxClearChildren = function(self)
			for _, child in self:GetChildren() do
				child:RobloxDestroy()
			end
		end,
	},
	PVInstance = {
		PivotTo = function(self, cframe)
			self:SetAttribute("Pivot", cframe)
		end,
		GetPivot = function(self)
			local pivot = self:GetAttribute("Pivot")
			if not pivot and self:IsA("Model") and self.PrimaryPart then
				pivot = self.PrimaryPart.CFrame
			end
			return pivot or CFrame.new()
		end,
	},
	Model = {
		SetPrimaryPartCFrame = function(self, cframe)
			self:SetAttribute("Pivot", cframe)
		end,
		GetBoundingBox = function(self)
			return self:GetPivot(), Vector3.one
		end,
		GetExtentsSize = function()
			return Vector3.one
		end,
		GetScale = function()
			return 1
		end,
		ScaleTo = function() end,
		GetExtentsSize = function()
			return Vector3.new(4, 4, 4)
		end,
	},
	ParticleEmitter = { Emit = function() end },
	Trail = { Clear = function() end },
	Sound = {
		Play = function(self)
			self:SetAttribute("Played", (self:GetAttribute("Played") or 0) + 1)
			self.Playing = true
		end,
		Stop = function(self)
			self.Playing = false
		end,
	},
	Folder = { -- SoundService ปลอม
		PlayLocalSound = function(self, sound)
			hearing[self:GetAttribute("Ear")](sound)
		end,
	},
	Animator = {
		LoadAnimation = function(_, animation)
			local track = { Length = 1, IsPlaying = false, Id = animation.AnimationId }
			function track:Play()
				track.IsPlaying = true
			end
			function track:Stop()
				track.IsPlaying = false
			end
			return track
		end,
	},
}
for class, methods in implemented do
	for name, fn in methods do
		roblox.implementMethod(class, name, fn)
	end
end

local function make(class: string, name: string, parent, properties)
	local instance = Instance.new(class)
	instance.Name = name
	if class == "Part" then
		instance.Size = Vector3.one
		instance.Position = Vector3.zero
	end
	for key, value in properties or {} do
		instance[key] = value
	end
	instance.Parent = parent
	return instance
end
World.make = make

-- ── ของที่อยู่ใน Studio (ชื่อทั้งหมดมาจากที่โค้ดเกมเรียกหา) ──────
local BUILDING_MODELS = {
	"Nexus",
	"ArcaneTurret",
	"ArtificerHut",
	"SummonAltar",
	"HeroCamp",
	"AetherWell",
	"AetherSiphon",
	"CrystalMine",
	"CrystalVault",
	"Tree",
}
local UNIT_MODELS = { "Goblin", "Barbarian", "Zombie" }
local GRID_SIZES = { "1*1Grid", "2*2Grid", "3*3Grid", "4*4Grid" }

local function gridModel(parent, name)
	local model = make("Model", name, parent)
	local part = make("Part", "Base", model)
	make("Attachment", "Attachment", part, { Position = roblox.Vector3.new(0, 8, 0) })
	model.PrimaryPart = part
end

-- clips: ชนิดทหาร (หรือ Default) → ชื่อคลิป → { { วินาที, ท่าของ Torso }, ... }
local function makeAssets(buildings: { string }, units: { string }, clips: any?)
	local assets = make("Folder", "Assets")
	local structure = make("Folder", "Structure", assets)
	for _, name in buildings do
		gridModel(make("Folder", name, structure), "1")
	end
	-- ป้อมที่หันได้: ฐาน → แท่นหมุน (Aim) → ลำกล้อง (Recoil)
	local turret = structure:FindFirstChild("ArcaneTurret")
	if turret then
		local base = turret["1"].PrimaryPart
		local deck, barrel = make("Part", "Deck", base.Parent), make("Part", "Barrel", base.Parent)
		local still = CFrame.new()
		make("Motor6D", "Aim", base, { Part0 = base, Part1 = deck, C0 = still, C1 = still })
		local recoil = make("Motor6D", "Recoil", deck, { Part0 = deck, Part1 = barrel, C0 = still, C1 = still })
		recoil:SetAttribute("Kick", 1)
		recoil:SetAttribute("Muzzle", roblox.Vector3.new(0, 0, -4))
	end
	local footprints = make("Folder", "FootPrints", structure)
	for _, size in GRID_SIZES do
		make("Texture", "Texture", make("Part", size, footprints), { Color3 = roblox.Color3.new() })
	end
	for _, name in { "CreatingBuilding", "UpgradingBuilding", "MoveIndicator" } do
		local folder = make("Folder", name, structure)
		for _, size in GRID_SIZES do
			gridModel(folder, size)
		end
	end

	local unitFolder = make("Folder", "Units", assets)
	for _, name in units do
		local model = make("Model", "1", make("Folder", name, unitFolder))
		local root = make("Part", if name == "Golem" then "Base" else "HumanoidRootPart", model) -- เหมือนในไฟล์จริง
		model.PrimaryPart = root
		local torso = make("Part", "Torso", model, { Anchored = true })
		make("Motor6D", "RootJoint", root, { Part0 = root, Part1 = torso })
		make("Animator", "Animator", make("AnimationController", "AnimationController", model))
	end
	local animations = make("Folder", "UnitsAnimations", assets)
	for name, byState in clips or {} do
		local folder = make("Folder", name, animations)
		for state, keys in byState do
			local isLoop = state == "Idle" or state == "Moving"
			local sequence = make("KeyframeSequence", state, folder, { Loop = isLoop })
			for _, key in keys do
				local frame = make("Keyframe", "Keyframe", sequence, { Time = key[1] })
				local root = make("Pose", "HumanoidRootPart", frame, { Weight = 0, CFrame = CFrame.new(9, 9, 9) })
				local style = roblox.Enum.PoseEasingStyle[key[3] or "Linear"]
				make("Pose", "Torso", root, { Weight = 1, CFrame = key[2], EasingStyle = style })
			end
		end
	end

	-- ลูกธนูสี่หน้าตาและแสงดาบ ที่ CombatEffects ใช้
	local vfx = make("Folder", "VFX", assets)
	local arrows = make("Folder", "Arrow", vfx)
	for level = 1, 4 do
		local arrow = make("Model", tostring(level), arrows)
		arrow.PrimaryPart = make("Part", "Root", arrow)
		make("Trail", "Trail", arrow.PrimaryPart)
	end
	local slash = make("Model", "SwordSlash", vfx)
	slash.PrimaryPart = make("Part", "Root", slash)
	make("Part", "Blade", slash):SetAttribute("Order", 0.5)

	local skin = make("Model", "Default", make("Folder", "MapSkin", assets))
	skin.PrimaryPart = make("Part", "Ground", skin)
	return assets
end

-- หน้าจอที่เคยวาดใน Studio: ยังอยู่ใน StarterGui แต่โค้ดต้องปิดไว้ (MainDisplayController)
local OLD_SCREENS = {
	ScreenGui = { "MainDisPlay", "MainInPut", "Shop", "RaidScreen" },
	BillboardGui = { "BuildingData", "PlaceBillderboards" },
}
local function makeOldScreens(gui): { any }
	local screens = {}
	for class, names in OLD_SCREENS do
		for _, name in names do
			local screen = make(class, name, gui, { ResetOnSpawn = true })
			make("TextLabel", "Old", screen, { Text = `old {name}` })
			table.insert(screens, screen)
		end
	end
	return screens
end

local function makeMap(zones: number)
	local map = make("Folder", "Map")
	local structure = make("Folder", "Structure", map)
	local size = ZONE_CELLS * CELL
	for index = 1, zones do
		local base = make("Folder", `Base{index}`, structure)
		local grid = make("Folder", "GridPart", base)
		make("Part", "LogicPart", grid, {
			Size = Vector3.new(size, 2, size),
			Position = Vector3.new(size / 2, 0, size / 2),
		})
		make("Part", "Center", grid, { Position = Vector3.new(size / 2, 0, size / 2) })
		make("Folder", "BattleFolder", base)
		make("Folder", "MapSkin", base)
	end
	local pool = make("Folder", "Pool")
	make("Folder", "Units", pool)
	make("Part", "Position", pool)
	return map, pool
end

-- ── DataStore ร่วมของทุกเซิร์ฟเวอร์ ──────────────────────────────
function World:_dataStoreService(task)
	local world = self
	-- world.ds = "down" → ทุกคำขอ error, "hang" → ไม่ตอบเลย
	-- "unpublished" → เทสใน Studio ก่อนเผยแพร่เกม: ขอตัว DataStore ก็ error แล้ว
	local function open()
		if world.ds == "unpublished" then
			error("You must publish this place to the web to access DataStore.")
		end
	end
	local function request()
		world.requests += 1
		if world.ds == "hang" then
			task.wait(1e6)
		end
		task.wait(world.storeDelay)
		if world.ds == "down" then
			error("502: API Services rejected request")
		end
	end
	local function bucket(kind, name)
		world.stores[kind .. name] = world.stores[kind .. name] or {}
		return world.stores[kind .. name]
	end

	local service = {}
	function service.GetDataStore(_, name)
		open()
		local data = bucket("", name)
		local store = {}
		local info = {
			GetUserIds = function()
				return {}
			end,
			GetMetadata = function()
				return {}
			end,
		}
		function store:GetAsync(key)
			request()
			return plainCopy(data[key], key), info
		end
		function store:SetAsync(key, value)
			request()
			data[key] = plainCopy(value, key)
		end
		function store:UpdateAsync(key, transform)
			request()
			local value = transform(plainCopy(data[key], key), if data[key] then info else nil)
			if value ~= nil then
				data[key] = plainCopy(value, key)
			end
			return plainCopy(data[key], key), info
		end
		function store:RemoveAsync(key)
			request()
			data[key] = nil
		end
		return store
	end
	function service.GetOrderedDataStore(_, name)
		open()
		local data = bucket("ordered:", name)
		local store = {}
		function store:SetAsync(key, value)
			assert(
				type(key) == "string" and value % 1 == 0 and value >= 0,
				"ordered store รับแค่จำนวนเต็ม"
			)
			request()
			data[key] = value
		end
		function store:GetAsync(key)
			request()
			return data[key]
		end
		function store:RemoveAsync(key)
			request()
			data[key] = nil
		end
		function store:GetSortedAsync(ascending, pageSize, minimum, maximum)
			assert(pageSize <= 100, "pageSize เกิน 100")
			request()
			local list = {}
			for key, value in data do
				if value >= (minimum or -math.huge) and value <= (maximum or math.huge) then
					table.insert(list, { key = key, value = value })
				end
			end
			table.sort(list, function(a, b)
				if a.value ~= b.value then
					return (a.value < b.value) == ascending
				end
				return a.key < b.key
			end)
			local page = table.move(list, 1, math.min(pageSize, #list), 1, {})
			return {
				GetCurrentPage = function()
					return page
				end,
			}
		end
		return store
	end
	return service
end

-- ── สภาพแวดล้อมร่วมของ server และ client ─────────────────────────
function World:_side(isServer: boolean, label: string, clockSkew: number)
	local world = self
	local h = Harness.new()
	local game = h:getGame()
	local task = self:_taskLibrary()
	local global = {}
	currentTask = task

	-- os.clock ของเครื่องจริงไม่เคยอยู่ใกล้ 0 (ProfileService ใช้ 0 แปลว่า "เขียนครั้งล่าสุดนานมาแล้ว")
	local function clock()
		if isServer then
			world._clockDrift += world.clockCost
			return 1000 + world.now + world._clockDrift
		end
		return 1000 + world.now
	end
	local environment = {
		task = task,
		_G = global,
		tick = clock,
		os = setmetatable({
			clock = clock,
			time = function()
				return math.floor(world:_wallTime() + clockSkew)
			end,
		}, { __index = os }),
		math = setmetatable({
			random = function(low, high)
				if not low then
					return world._random:NextNumber()
				end
				return if high then world._random:NextInteger(low, high) else world._random:NextInteger(1, low)
			end,
		}, { __index = math }),
		print = function() end,
		warn = function(...)
			local parts = {}
			for index, part in { ... } do
				parts[index] = tostring(part)
			end
			local message = `{label}: {table.concat(parts, " ")}`
			table.insert(world.warnings, message)
			if message:find("Unhandled Promise rejection", 1, true) then
				table.insert(world.errors, message)
			end
		end,
		TweenInfo = {
			new = function(time)
				return { Time = time or 1 }
			end,
		},
		RaycastParams = {
			new = function()
				return {}
			end,
		},
	}
	for _, name in { "Vector3", "Vector2", "Color3", "UDim", "UDim2", "Enum", "Instance", "Rect", "NumberRange" } do
		environment[name] = roblox[name]
	end
	for _, name in { "ColorSequence", "NumberSequence", "ColorSequenceKeypoint", "NumberSequenceKeypoint" } do
		environment[name] = roblox[name]
	end
	environment.CFrame = CFrame
	environment.typeof = typeof
	local makeEnv = h._makeEnv
	h._makeEnv = function(harness, node)
		local env = makeEnv(harness, node)
		for key, value in environment do
			env[key] = value
		end
		return env
	end

	-- GetService สร้าง node ว่างให้บริการที่ไม่รู้จัก; ใส่ฟังก์ชันปลอมลงไปตรงๆ
	local function service(name: string, members)
		local node = game:GetService(name)
		for key, value in members do
			rawset(node, key, value)
		end
		return node
	end

	local heartbeat = newSignal(task)
	local renderSteps = {}
	service("RunService", {
		Heartbeat = heartbeat,
		RenderStepped = heartbeat,
		PreSimulation = heartbeat,
		PreRender = heartbeat,
		IsStudio = function()
			return world.studio == true
		end,
		IsServer = function()
			return isServer
		end,
		IsClient = function()
			return not isServer
		end,
		IsRunning = function()
			return true
		end,
		BindToRenderStep = function(_, name, _, fn)
			renderSteps[name] = fn
		end,
		UnbindFromRenderStep = function(_, name)
			renderSteps[name] = nil
		end,
	})
	service("Debris", {
		AddItem = function(_, instance, seconds)
			task.delay(seconds or 10, function()
				instance:RobloxDestroy()
			end)
		end,
	})
	service("Workspace", {
		GetServerTimeNow = function()
			return world:_wallTime()
		end,
		BulkMoveTo = function(_, parts, places)
			for index, part in parts do
				part.CFrame = places[index]
			end
		end,
	})

	local side = { h = h, game = game, task = task, service = service, global = global, running = true }
	task.spawn(function()
		while side.running do
			local elapsed = task.wait()
			currentTask = task
			heartbeat:Fire(elapsed)
			for _, fn in renderSteps do
				fn(elapsed)
			end
		end
	end)
	return side
end

function World.new(options)
	local self = setmetatable({}, World)
	options = options or {}
	self.now, self._seq, self._queue = 0, 0, {}
	self._skipped = 0
	self.errors, self.warnings = {}, {}
	self.stores, self.requests = {}, 0
	self.latency = options.latency or 0.05 -- วินาทีต่อเที่ยว
	self.frame = options.frame or 1 / 30 -- วินาทีต่อเฟรม หรือฟังก์ชันที่คืนค่านั้น
	self.storeDelay = options.storeDelay or 0.1
	self.studio = options.studio -- true = กด Play ใน Studio: ProfileService เช็คว่าใช้ DataStore ได้ไหม และโหลดโฟลเดอร์ Dev
	self.clockCost = 0 -- วินาทีที่ os.clock ของ server เดินเองทุกครั้งที่ถูกอ่าน (จำลองเครื่องช้า)
	self._clockDrift = 0
	self._servers = {}
	self._topics = {}
	self.receipts = {} -- userId → ใบเสร็จ Robux ที่เกมยังไม่ตอบ PurchaseGranted
	local seed = options.seed or 1
	self._random = {
		NextNumber = function()
			seed = (seed * 16807) % 2147483647
			return seed / 2147483647
		end,
		NextInteger = function(random, low, high)
			return low + math.floor(random:NextNumber() * (high - low + 1))
		end,
	}
	return self
end

-- โลกที่มีเซิร์ฟเวอร์เดียว ผู้เล่นคนเดียว; save = field ในเซฟที่ต่างจากผู้เล่นใหม่
function World.solo(save, options)
	local world = World.new(options)
	world:save(7, save or {})
	local server = world:server(options)
	return server:join({ UserId = 7, Name = "Me" }, options), world, server
end

-- ผู้เล่นคนอื่นที่ออฟไลน์อยู่และถูกสุ่มเจอตอน raid ได้
function World:rival(userId: number, data)
	self:save(userId, data)
	self.stores["ordered:COB_Trophies_v1"] = self.stores["ordered:COB_Trophies_v1"] or {}
	self.stores["ordered:COB_Trophies_v1"][tostring(userId)] = data.Trophies or 0
end

-- เซฟใน DataStore; ProfileService เติม field ที่ไม่ได้ให้มาจากค่าเริ่มต้นของเกม
function World:save(userId: number, data)
	data = table.clone(data)
	data.ObstacleAt = data.ObstacleAt or 9e9 -- ต้นไม้กับหินไม่งอกมาขวางเทสที่ไม่เกี่ยว
	data.Raids = data.Raids or 3 -- คนที่มีเซฟเลยช่วงมือใหม่มาแล้ว (RaidConfig.BEGINNER_RAIDS)
	self.stores.COB_PlayerData_v1 = self.stores.COB_PlayerData_v1 or {}
	self.stores.COB_PlayerData_v1[`Player_{userId}`] = {
		Data = plainCopy(data, "save"),
		MetaData = {
			ProfileCreateTime = START_TIME,
			SessionLoadCount = 1,
			MetaTags = {},
			LastUpdate = START_TIME,
		},
		GlobalUpdates = { 0, {} },
		RobloxMetaData = {},
		UserIds = {},
	}
end

function World:saved(userId: number)
	local record = (self.stores.COB_PlayerData_v1 or {})[`Player_{userId}`]
	return if record then record.Data else nil
end

-- ── เซิร์ฟเวอร์ ──────────────────────────────────────────────────
function World:server(options)
	options = options or {}
	local index = #self._servers + 1
	local side = self:_side(true, `S{index}`, 0)
	local server = setmetatable({ world = self, side = side, online = {}, clients = {} }, Server)
	table.insert(self._servers, server)
	local game, task = side.game, side.task

	rawset(game, "JobId", `job-{index}`)
	rawset(game, "PlaceId", 1)
	server._closing = {}
	rawset(game, "BindToClose", function(_, fn)
		table.insert(server._closing, fn)
	end)
	server.PlayerAdded, server.PlayerRemoving = newSignal(task), newSignal(task)
	side.service("Players", {
		PlayerAdded = server.PlayerAdded,
		PlayerRemoving = server.PlayerRemoving,
		GetPlayers = function()
			return table.clone(server.online)
		end,
		GetPlayerByUserId = function(_, userId)
			for _, player in server.online do
				if player.UserId == userId then
					return player
				end
			end
			return nil
		end,
	})
	side.service("DataStoreService", self:_dataStoreService(task))
	local world = self
	side.service("MessagingService", {
		PublishAsync = function(_, topic, message)
			task.wait(world.storeDelay)
			if world.ds == "down" then
				error("MessagingService down")
			end
			local copy = plainCopy(message, topic)
			for _, listener in world._topics[topic] or {} do
				task.delay(0.2, listener, { Data = plainCopy(copy, topic), Sent = world:time() })
			end
		end,
		SubscribeAsync = function(_, topic, fn)
			world._topics[topic] = world._topics[topic] or {}
			table.insert(world._topics[topic], fn)
			return {
				Disconnect = function()
					local at = table.find(world._topics[topic], fn)
					if at then
						table.remove(world._topics[topic], at)
					end
				end,
			}
		end,
	})
	side.service("UserService", {
		GetUserInfosByUserIdsAsync = function(_, userIds)
			task.wait(0.05)
			local infos = {}
			for _, userId in userIds do
				table.insert(infos, { Id = userId, Username = `User{userId}` })
			end
			return infos
		end,
	})
	side.service("TextService", {
		FilterStringAsync = function(_, text)
			task.wait(0.05)
			local filtered = text:gsub("[Bb]adword", "#######")
			return {
				GetNonChatStringForBroadcastAsync = function()
					return filtered
				end,
			}
		end,
	})

	-- ปลายทาง RemoteEvent ฝั่ง server; Zap จริงเข้ารหัสและถอดรหัสทั้งสองด้าน
	local toServer = newSignal(task)
	server._toServer = toServer
	local remote = {
		OnServerEvent = toServer,
		IsA = function()
			return true
		end,
		FireClient = function(_, player, buff, instances)
			local client = server.clients[player.UserId]
			if client then
				local payload = plainCopy(instances, `server → {player.Name}`)
				client._downAt = math.max(client._downAt, world.now + world.latency)
				-- _push ไม่ใช่ task.delay: เวลาเฟรมที่สุ่มใหม่ทุกครั้งทำให้ข้อความแซงกันได้ ซึ่ง Roblox ไม่ยอมให้เกิด
				world:_push(
					task,
					client._downAt,
					coroutine.create(function()
						client._toClient:Fire(buff, payload)
					end)
				)
			end
		end,
	}
	game.ReplicatedStorage.__children.ZAP = {
		FindFirstChild = function()
			return remote
		end,
	}

	local map, pool = makeMap(options.zones or 4)
	game:GetService("Workspace").__children.Map = map
	game:GetService("Workspace").__children.Pool = pool
	game.ReplicatedStorage.__children.Assets = makeAssets({}, {})
	local noop = function() end
	side.h:mock("ReplicatedStorage.Packages._Index.evaera_cmdr@1.12.0.cmdr", {
		RegisterDefaultCommands = noop,
		RegisterCommandsIn = noop,
		RegisterHooksIn = noop,
	})

	task.spawn(function()
		side.h:require("ServerScriptService.Server")
	end)
	self:step(0.5)
	server.locator = side.h:require("ServerScriptService.Utils.ServiceLocator")
	server.bus = side.h:require("ReplicatedStorage.SystemsShared.EventBus")
	server.events = side.h:require("ReplicatedStorage.Shared.Events")
	return server
end

-- ทำงานในเธรดของ server (เรียกฟังก์ชันที่ yield ได้)
function Server:run(fn: () -> ())
	currentTask = self.side.task
	self.side.task.spawn(fn)
end

function Server:service(name: string)
	return self.locator:Get(name) or error(`ไม่มี service {name}`)
end

-- options: skew = นาฬิกาเครื่องผู้เล่นเพี้ยนกี่วินาที
function Server:join(who, options)
	options = options or {}
	local world = self.world
	local player = {
		Name = who.Name or `Player{who.UserId}`,
		DisplayName = who.Name or `Player{who.UserId}`,
		UserId = who.UserId,
		Parent = true,
	}
	local client = setmetatable({ world = world, server = self, player = player, _downAt = 0, _upAt = 0 }, Client)
	function player.Kick(_, reason)
		client.kicked = reason or "kicked"
		self:leave(client)
	end
	self.clients[player.UserId] = client
	table.insert(self.online, player)
	self.PlayerAdded:Fire(player)
	self:_sendReceipts(client)
	client:_boot(options)
	world:step(options.settle or 2)
	return client
end

-- จ่าย Robux ซื้อสินค้า; Roblox ส่งใบเสร็จที่ค้างอยู่ทุกใบให้เกมใหม่ทุกครั้งที่ซื้อหรือเข้าเกม
function Server:buy(client, productId: number)
	local receipts = self.world.receipts
	local userId = client.player.UserId
	receipts[userId] = receipts[userId] or {}
	self.world._purchases = (self.world._purchases or 0) + 1
	table.insert(receipts[userId], {
		PurchaseId = `purchase-{self.world._purchases}`,
		PlayerId = userId,
		ProductId = productId,
		PlaceIdWherePurchased = 1,
		CurrencySpent = 49,
	})
	self:_sendReceipts(client)
end

function Server:_sendReceipts(client)
	local pending = self.world.receipts[client.player.UserId] or {}
	for _, receipt in table.clone(pending) do
		self.side.task.spawn(function()
			local decision = self.side.game:GetService("MarketplaceService").ProcessReceipt(table.clone(receipt))
			local index = table.find(pending, receipt)
			if decision == roblox.Enum.ProductPurchaseDecision.PurchaseGranted and index then
				table.remove(pending, index)
			end
		end)
	end
end

-- เซิร์ฟเวอร์ล่ม: ทุกเธรดหยุดทันที ไม่มีการเซฟ ไม่มี PlayerRemoving
function Server:crash()
	self.side.task.isDead = true
	self.side.running = false
	for _, client in self.clients do
		client.side.task.isDead = true
		client.side.running = false
	end
	self.clients, self.online = {}, {}
end

function Server:leave(client)
	local player = client.player
	local index = table.find(self.online, player)
	if not index then
		return
	end
	table.remove(self.online, index)
	self.clients[player.UserId] = nil
	if client.side then
		client.side.running = false
	end
	self.PlayerRemoving:Fire(player)
	player.Parent = nil
end

-- ปิดเซิร์ฟเวอร์แบบที่ Roblox ทำ: เรียก BindToClose แล้วรอเซฟ
function Server:close()
	for _, client in table.clone(self.clients) do
		self:leave(client)
	end
	for _, fn in self._closing do
		self.side.task.spawn(fn)
	end
	self.world:step(30)
	self.side.running = false
end

-- ── ผู้เล่น ──────────────────────────────────────────────────────
function Client:_boot(options)
	local world, server = self.world, self.server
	local side = world:_side(false, self.player.Name, options.skew or 0)
	self.side = side
	local game, task = side.game, side.task

	self._toClient = newSignal(task)
	local remote = {
		OnClientEvent = self._toClient,
		IsA = function()
			return true
		end,
		FireServer = function(_, buff, instances)
			self._upAt = math.max(self._upAt, world.now + (self.lag or world.latency))
			world:_push(
				task,
				self._upAt,
				coroutine.create(function()
					if server.clients[self.player.UserId] == self then
						server._toServer:Fire(self.player, buff, instances)
					end
				end)
			)
		end,
	}
	game.ReplicatedStorage.__children.ZAP = {
		WaitForChild = function()
			return remote
		end,
	}

	self.gui = make("Folder", "PlayerGui")
	makeOldScreens(self.gui)
	local map, pool = makeMap(options.zones or 4)
	local workspace = game:GetService("Workspace")
	workspace.__children.Map, workspace.__children.Pool = map, pool
	self.map, self.pool = map, pool
	game.ReplicatedStorage.__children.Assets =
		makeAssets(options.buildingModels or BUILDING_MODELS, options.unitModels or UNIT_MODELS, options.clips)

	side.service("Workspace", {
		-- กล้องมองดิ่งลงมาตรงกลางจอ: จุดบนจอ (x, y) = จุดบนพื้น (x, z) เลื่อนตามจุดที่กล้องมอง
		-- InputObject.Position นับจากใต้แถบบนของ Roblox (58 จุด) คู่กับ ScreenPointToRay เท่านั้น
		CurrentCamera = {
			ViewportSize = World.VIEW,
			FieldOfView = 70,
			ScreenPointToRay = function(_, x, y)
				local moved = self:_cameraMoved()
				return { Origin = Vector3.new(x + moved.X, 100, y + moved.Z), Direction = Vector3.new(0, -1, 0) }
			end,
			ViewportPointToRay = function(camera, x, y)
				return camera:ScreenPointToRay(x, y - 58)
			end,
			GetPropertyChangedSignal = function()
				return newSignal(task)
			end,
		},
		Raycast = function()
			return self.aim
		end,
	})
	self.input = { InputBegan = newSignal(task), InputChanged = newSignal(task), InputEnded = newSignal(task) }
	side.service("UserInputService", self.input)
	side.service("GuiService", {
		-- นับจากใต้แถบบนของ Roblox (58 จุด) ซึ่งมีปุ่มของมันอยู่ทางซ้าย
		GetInsetArea = function(_, insets)
			if insets == roblox.Enum.ScreenInsets.TopbarSafeInsets then
				return roblox.Rect.new(164, -58, World.VIEW.X, 0)
			end
			return roblox.Rect.new(0, -58, World.VIEW.X, World.VIEW.Y - 58)
		end,
	})
	side.service("TweenService", {
		Create = function(_, instance, info, goals)
			local tween = { Completed = newSignal(task) }
			function tween.Play()
				task.delay(info.Time, function()
					for key, value in goals do
						instance[key] = value
					end
					tween.Completed:Fire()
				end)
			end
			function tween.Cancel() end
			return tween
		end,
	})
	self.sounds = {} -- ทุกเสียงที่ได้ยินตั้งแต่บูต
	table.insert(hearing, function(sound)
		table.insert(self.sounds, { Name = sound.Name, At = world.now })
	end)
	self.soundService = make("Folder", "SoundService") -- ของจริง เพราะเพลงต้องมีที่อยู่
	self.soundService:SetAttribute("Ear", #hearing)
	game.__children.SoundService = self.soundService
	side.service("ContentProvider", { PreloadAsync = function() end })
	side.service("TextService", {
		-- ประมาณเอา: ตัวอักษรกว้างครึ่งหนึ่งของความสูง
		GetTextSize = function(_, text, size, _, room)
			local width = utf8.len(text) * size / 2
			return roblox.Vector2.new(math.min(width, room.X), math.max(1, math.ceil(width / room.X)) * size)
		end,
	})
	self.coreGui = {} -- ส่วนของจอที่ Roblox วาดเอง ซึ่งเกมสั่งเปิดปิด
	local coreCalls = 0
	side.service("StarterGui", {
		SetCoreGuiEnabled = function(_, kind, isOn)
			self.coreGui[kind.Name] = isOn
		end,
		SetCore = function(_, name, value)
			coreCalls += 1
			assert(coreCalls > 1, `{name} has not been registered by the CoreScripts`) -- เหมือนของจริง: เรียกเร็วไป
			self.coreGui[name] = value
		end,
	})
	side.service("MarketplaceService", {
		GetProductInfoAsync = function(_, productId)
			task.wait(0.2)
			return { ProductId = productId, PriceInRobux = 49 }
		end,
		PromptProductPurchase = function(_, _, productId) -- ผู้เล่นในโลกนี้กดยืนยันเสมอ
			server:buy(self, productId)
		end,
	})
	side.service("Players", {
		LocalPlayer = {
			Name = self.player.Name,
			UserId = self.player.UserId,
			WaitForChild = function()
				return self.gui
			end,
		},
		PlayerRemoving = newSignal(task),
		PlayerAdded = newSignal(task),
	})
	side.h:mock("ReplicatedStorage.CmdrClient", { SetActivationKeys = function() end })
	game.ReplicatedStorage.__children.CmdrClient = setmetatable(
		{ __fullName = "ReplicatedStorage.CmdrClient" },
		{ __index = game.ReplicatedStorage }
	)

	game.StarterPlayer.StarterPlayerScripts:GetService("Dev") -- โฟลเดอร์ว่าง sourcemap ไม่ใส่มาให้
	task.spawn(function()
		side.h:require("StarterPlayer.StarterPlayerScripts.Client")
	end)
	self.bus = side.h:require("ReplicatedStorage.SystemsShared.EventBus")
	self.events = side.h:require("ReplicatedStorage.Shared.Events")
	self.zap = side.h:require("ReplicatedStorage.Shared.ZapClient")
end

-- จดทุกครั้งที่ภาพนี้ใน CombatEffects ถูกเรียกตั้งแต่ตอนนี้ (ยังวาดตามปกติ): { { ค่าที่ส่งมา... }, ... }
function Client:watch(name: string)
	local effects = self.side.h:require("ReplicatedStorage.Utils.CombatEffects")
	local calls, draw = {}, effects[name] or error(`ไม่มีภาพชื่อ {name}`)
	effects[name] = function(...)
		table.insert(calls, { ... })
		return draw(...)
	end
	return calls
end

function Client:controller(name: string)
	return self.side.global.ControllerLocator:Get(name) or error(`ไม่มี controller {name}`)
end

-- เซฟสดบน server
function Client:data()
	local profile = self.server:service("PlayerDataService"):GetProfile(self.player)
	return assert(profile, `{self.player.Name} ยังไม่มีเซฟ`).Data
end

-- เปลี่ยนค่าในเซฟผ่าน PlayerDataService จริง แล้วรอให้ถึงเครื่องผู้เล่น
function Client:give(key: string, value: any)
	self.server:service("PlayerDataService"):Set(self.player, key, value)
	self.world:step(self.world.latency + 0.1)
end

-- ข้อความที่ผู้เล่นโกงส่งเอง ไม่ผ่าน UI
function Client:forge(remoteName: string, payload: any)
	self.zap[remoteName].Fire(payload)
	self.world:step(self.world.latency + 0.05)
end

-- เก็บทุก event ที่ client ได้รับ/ส่ง ไว้ดูทีหลัง
function Client:record(eventName: string)
	local list = {}
	self.bus:On(self.events[eventName], function(data)
		table.insert(list, if data == nil then "nil" else data)
	end)
	return list
end

-- ── สิ่งที่ผู้เล่นเห็นและกดได้ ────────────────────────────────────
local function isShown(instance): boolean
	local current = instance
	while current do
		if current:IsA("GuiObject") and not current.Visible then
			return false
		end
		if current:IsA("LayerCollector") and not current.Enabled then
			return false
		end
		current = current.Parent
	end
	return true
end

-- ทุกชิ้นที่มองเห็นอยู่ใต้ root จากบนลงล่าง
local function eachShown(root, visit: (element: any) -> ())
	for _, child in root:GetChildren() do
		local isHidden = (child:IsA("GuiObject") and not child.Visible)
			or (child:IsA("LayerCollector") and not child.Enabled)
		if not isHidden then
			visit(child)
			eachShown(child, visit)
		end
	end
end

-- ทุกคำที่เห็นในชิ้นนี้ต่อกัน; ไอคอนอ่านเป็นชื่อของมัน (Icons.luau) เช่น "Upgrade 380 Aethers"
local function read(element): string
	local words = {}
	local function add(part)
		local text = ""
		if part:IsA("TextLabel") and part:FindFirstChildOfClass("ImageLabel") then
			text = part.Name
		elseif part:IsA("TextLabel") or part:IsA("TextButton") then
			text = part.Text
		end
		if text ~= "" then
			table.insert(words, text)
		end
	end
	add(element)
	eachShown(element, add)
	return table.concat(words, " ")
end
Client.read = function(_, element): string
	return read(element)
end

-- แถวของการ์ดหรือของคอลัมน์ไม่นับเป็นหนึ่งแถว ไม่งั้นคำจากการ์ดคนละใบจะดูเหมือนอยู่ด้วยกัน
-- (แถวถูกใช้ซ้ำ: การ์ดของแท็บก่อนอาจยังซ่อนอยู่ข้างใน)
local function hasParts(row): boolean
	for _, child in row:GetChildren() do
		local isCard = child:IsA("GuiButton") and child:FindFirstChild("Strip", true)
		if (isCard or child:IsA("ScrollingFrame")) and child.Visible then
			return true
		end
	end
	return false
end

-- ทุกอย่างที่อ่านได้บนจอ: ทั้งแถว ทั้งปุ่ม และข้อความเดี่ยวๆ
function Client:texts(): { string }
	local list = {}
	eachShown(self.gui, function(element)
		local isRow = element.Name:match("^Row%d") and not hasParts(element)
		if element:IsA("TextLabel") or element:IsA("GuiButton") or isRow then
			local text = read(element)
			if text ~= "" then
				table.insert(list, text)
			end
		end
	end)
	return list
end

-- แถว การ์ด ปุ่ม หรือข้อความแรกบนจอที่มีคำที่ถามครบทุกคำ; nil = ไม่เห็น
function Client:sees(...: string): string?
	for _, shown in self:texts() do
		local hasAll = true
		for _, text in { ... } do
			hasAll = hasAll and shown:find(text, 1, true) ~= nil
		end
		if hasAll then
			return shown
		end
	end
	return nil
end

-- ทุกปุ่มที่มองเห็นอยู่
function Client:buttons(root): { any }
	local list = {}
	if not root or isShown(root) then
		eachShown(root or self.gui, function(element)
			if element:IsA("GuiButton") then
				table.insert(list, element)
			end
		end)
	end
	return list
end

-- หน้าต่างที่เปิดอยู่ (Ui.window); nil = ไม่มี
function Client:window()
	for _, screen in self.gui:GetChildren() do
		if screen.Enabled and screen:FindFirstChild("Dim", true) then
			return screen
		end
	end
	return nil
end

-- หน้าต่างบังทุกอย่างข้างหลัง: ผู้เล่นต้องแตะนอกหน้าต่างเพื่อปิดก่อน ถึงจะแตะ button (หรือพื้น) ได้
function Client:_reach(button)
	local window = self:window()
	if window and not (button and button:IsDescendantOf(window)) then
		self:_click(window:FindFirstChild("Dim", true))
	end
end

-- กดปุ่มที่มองเห็นอยู่ หาจากชื่อ ข้อความบนปุ่ม หรือข้อความที่ขึ้นต้น (within = ชื่อจอหรือกรอบที่ปุ่มอยู่ข้างใน)
function Client:press(label: string, within: string?)
	currentTask = self.side.task
	local root = if within then self.gui:FindFirstChild(within, true) else self.gui
	assert(root, `ไม่มี {within}`)
	local window, found, foundRank = self:window(), nil, 0
	for _, element in self:buttons(root) do
		local text = read(element)
		local rank = if element.Name == label or text == label then 2 elseif text:sub(1, #label) == label then 1 else 0
		if rank > 0 and window and element:IsDescendantOf(window) then
			rank += 2 -- ปุ่มในหน้าต่างอยู่หน้าสุด
		end
		if rank > foundRank then
			found, foundRank = element, rank
		end
	end
	if not found then
		error(`ไม่เห็นปุ่ม "{label}"; บนจอมี: {read(self.gui)}`, 2)
	end
	self:_reach(found)
	self:_click(found)
	return found
end

-- ปุ่มที่สร้างหลังบูตยังไม่เคยถูกประกาศด้วย DescendantAdded จึงประกาศก่อนกดครั้งแรก
function Client:_click(button)
	currentTask = self.side.task
	if not button:GetAttribute("Announced") then
		button:SetAttribute("Announced", true)
		self.gui.DescendantAdded:Fire(button)
	end
	button.Activated:Fire()
	button.MouseButton1Click:Fire()
end

-- กดปุ่มค้างไว้ seconds แล้วปล่อย; isDragged = นิ้วลากรายการให้เลื่อนไปด้วย
function Client:holdButton(button, seconds: number, isDragged: boolean?)
	currentTask = self.side.task
	button.AbsolutePosition = roblox.Vector2.zero
	button.GuiState = roblox.Enum.GuiState.Press
	signalOf(button, "changed_GuiState"):Fire()
	if isDragged then
		button.AbsolutePosition = roblox.Vector2.new(0, 20)
	end
	self.world:step(seconds)
	button.GuiState = roblox.Enum.GuiState.Idle
	signalOf(button, "changed_GuiState"):Fire()
	if not isDragged then
		self:_click(button)
	end
end

-- กดในแถวหรือการ์ดที่มีข้อความ rowText; ไม่ใส่ button = ปุ่มแรกของแถว หรือตัวการ์ดเอง
function Client:pressRow(rowText: string, button: string?)
	currentTask = self.side.task
	local function isWanted(element): boolean
		return element:IsA("GuiButton")
			and element.Visible
			and (not button or element.Name == button or read(element):sub(1, #button) == button)
	end
	local found = nil
	eachShown(self.gui, function(row)
		if found or not row.Name:match("^Row%d") or not read(row):find(rowText, 1, true) then
			return
		end
		local exact = if button then row:FindFirstChild(button) else nil
		if exact and exact:IsA("GuiButton") and exact.Visible then
			found = exact -- "Upgrade" ไม่ใช่ "Upgrade 5"
			return
		end
		for _, element in row:GetChildren() do
			local isCard = element:IsA("GuiButton") and element:FindFirstChild("Strip", true) ~= nil
			if isCard and element.Visible and read(element):find(rowText, 1, true) then
				found = if button then nil else element
				for _, inside in element:FindFirstChild("Face"):GetChildren() do
					found = found or (if isWanted(inside) then inside else nil)
				end
				return
			elseif not isCard and isWanted(element) then
				-- ปุ่มชิดขวาทั้งหมด ยิ่งอยู่ซ้าย Offset ยิ่งน้อย
				if not found or element.Position.X.Offset < found.Position.X.Offset then
					found = element
				end
			end
		end
	end)
	if not found then
		error(
			`ไม่เห็นปุ่ม {button or ""} ในแถว "{rowText}"; บนจอมี: {read(
				self.gui
			)}`,
			2
		)
	end
	self:_reach(found)
	self:_click(found)
	return found
end

-- เลิก raid; ระหว่างสู้เกมถามก่อนว่าแน่ใจไหม จึงกดสองครั้ง
function Client:giveUp()
	if self:sees("End battle") then
		self:press("End battle")
		self:press("End battle")
	else
		self:press("Go home")
	end
end

-- ตัวละครเกิดใหม่: Roblox ก๊อปหน้าจอใน StarterGui ให้อีกชุด
function Client:respawn()
	for _, screen in makeOldScreens(self.gui) do
		self.gui.ChildAdded:Fire(screen)
	end
	self.world:step(0.1)
end

-- พิมพ์ในช่องที่มีคำบอกใบ้ hint แล้วกด Enter
function Client:type(hint: string, text: string)
	currentTask = self.side.task
	for _, box in self.gui:GetDescendants() do
		if box:IsA("TextBox") and isShown(box) and box.PlaceholderText:find(hint, 1, true) then
			box.Text = text
			box.FocusLost:Fire(true)
			return
		end
	end
	error(`ไม่เห็นช่องพิมพ์ "{hint}"`, 2)
end

local function pointer(kind: string, x: number, z: number)
	return { UserInputType = roblox.Enum.UserInputType[kind], Position = Vector3.new(x, z, 0) }
end

-- กล้องเลื่อนจากกลางฐานไปเท่าไหร่
function Client:_cameraMoved(): any
	local camera = self:controller("CameraController")
	self._cameraStart = self._cameraStart or camera:GetFocus()
	return camera:GetFocus() - self._cameraStart
end

-- นิ้วหรือปุ่มเมาส์ที่กดค้างที่จุด (x, z) บนจอ; ต่อด้วย :moveTo(x, z) และ :up(โดนปุ่มอื่นไหม)
-- ทำตามเอกสาร Roblox: นิ้วใช้ InputObject เดียวที่ Position เปลี่ยนไปเรื่อยๆ
-- ส่วนของปุ่มเมาส์ค้างอยู่ที่จุดที่กด การขยับมาเป็น MouseMovement
function Client:hold(kind: string, x: number, z: number)
	local signals = self.input
	local input = pointer(kind, x, z)
	local held = { input = input }
	function held:moveTo(toX: number, toZ: number)
		local moved = input
		if kind == "Touch" then
			input.Position = Vector3.new(toX, toZ, 0)
		else
			moved = pointer("MouseMovement", toX, toZ)
		end
		signals.InputChanged:Fire(moved, false)
	end
	function held:up(processed: boolean?)
		signals.InputEnded:Fire(input, processed == true)
	end
	currentTask = self.side.task
	signals.InputBegan:Fire(input, false)
	return held
end

-- แตะพื้นที่ช่อง (gridX, gridZ)
function Client:tap(gridX: number, gridZ: number, kind: string?)
	self:_reach()
	local input = pointer(kind or "MouseButton1", (gridX + 0.5) * CELL, (gridZ + 0.5) * CELL)
	self.input.InputBegan:Fire(input, false)
	self.input.InputEnded:Fire(input, false)
end

function Client:buildingModel(buildingId: string)
	local building = self:controller("BuildingStore"):GetBuildingData(buildingId)
	return building and building.BuildingModel
end

-- คลิกที่ตึกของตัวเอง
function Client:clickBuilding(buildingId: string)
	self:_reach()
	local model = assert(self:buildingModel(buildingId), `ไม่มีโมเดลของ {buildingId}`)
	self.aim = { Instance = model.PrimaryPart, Position = Vector3.zero }
	local input = pointer("MouseButton1", 0, 0)
	self.input.InputBegan:Fire(input, false)
	self.input.InputEnded:Fire(input, false)
	self.aim = nil
end

-- เลือกตึกจากร้าน วางที่ช่อง แล้วกดยืนยัน
function Client:place(kind: string, gridX: number, gridZ: number)
	currentTask = self.side.task
	local controller = self:controller("BuildingController")
	controller:_startPlacement(kind)
	controller:_moveTo(gridX, gridZ)
	controller:_confirmPlacement()
	controller:_stopPlacement()
end

function Client:move(buildingId: string, gridX: number, gridZ: number)
	currentTask = self.side.task
	local controller = self:controller("BuildingController")
	controller:MoveBuilding(buildingId)
	controller:_moveTo(gridX, gridZ)
	controller:_confirmMove()
end

-- เลือกการ์ดทหารใน raid แล้ววางที่ช่อง
function Client:deploy(unitEnum: number, gridX: number, gridZ: number)
	for _, card in self:controller("InraidController")._cards do
		if card.UnitEnum == unitEnum and not card.Skill then
			self:_click(card.Button)
			self:tap(gridX, gridZ)
			return
		end
	end
	error(`ไม่มีการ์ดทหาร {unitEnum}`, 2)
end

-- กดปุ่ม raid แล้วโจมตี รอจนฐานเป้าหมายขึ้นจอ; คืนข้อมูลเป้าหมาย
function Client:search(): any
	local found = nil
	local connection = self.bus:On(self.events.S2C_FOUND_RAID_TARGET, function(data)
		found = data
	end)
	self:press("RaidButton")
	self:press("Attack!")
	for _ = 1, 200 do
		if found then
			break
		end
		self.world:step(0.05)
	end
	connection:Disconnect()
	self.world:step(0.05)
	return found
end

-- match ที่ server จำไว้
function Client:match()
	return self.server:service("BattleService")._PlayerInmatch[self.player]
end

-- ฐานที่ server เก็บ กับฐานที่ผู้เล่นเห็น เขียนเป็นข้อความไว้เทียบกัน
function Client:bases(): (string, string)
	local onServer, onClient = {}, {}
	for id, b in self:data().PlayerBuildings do
		table.insert(onServer, `{id}:{b[1]},{b[2]} type {b[3]} L{b[4]}`)
	end
	for id, b in self:controller("BuildingStore"):GetBuildings() do
		if not id:find("preview") then -- ตึกที่กำลังเลือกที่วาง ยังไม่ใช่ของจริง
			table.insert(onClient, `{id}:{b.Gridx},{b.Gridz} type {b.BuildingEnum} L{b.BuildingLevel}`)
		end
	end
	table.sort(onServer)
	table.sort(onClient)
	return table.concat(onServer, " | "), table.concat(onClient, " | ")
end

return World
