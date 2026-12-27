--!strict
-- เสียงทั้งเกม (ฝั่ง client เท่านั้น): Sounds.play("Place"), เสียงที่วนอยู่ตลอดดู Sounds.scene
-- Volume ปรับตามความดังของแต่ละไฟล์ ไม่ใช่ความสำคัญ: เปลี่ยนไฟล์แล้วต้องฟังและตั้งใหม่
-- id ที่ไม่มีจริงแค่เงียบและเตือนใน Output เกมไม่พัง
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

type SoundData = {
	Id: string,
	Volume: number,
	Start: number?, -- เริ่มที่วินาทีไหนของไฟล์
	Gap: number?, -- วินาที ห่างจากครั้งก่อนอย่างน้อยเท่านี้
	Scene: string?, -- วนไปเรื่อยๆ ระหว่างอยู่ในฉากนี้
}

local MIN_GAP = 0.08 -- วินาที: ทหาร 50 ตัวตีพร้อมกันให้ดังเท่าไม่กี่ตัว
local FADE = TweenInfo.new(1.5)

local SOUNDS: { [string]: SoundData } = {
	-- หน้าจอ
	Click = { Id = "rbxassetid://116151396054548", Volume = 0.66 },
	Open = { Id = "rbxassetid://77002371364782", Volume = 0.3 },
	Notice = { Id = "rbxassetid://127857920505837", Volume = 0.21 },
	Buy = { Id = "rbxassetid://108223788998303", Volume = 0.35 },
	Win = { Id = "rbxassetid://104530551146902", Volume = 0.4 },
	Lose = { Id = "rbxassetid://119029130642895", Volume = 0.29 },
	Star = { Id = "rbxassetid://86184969519369", Volume = 0.53 },
	ItemFound = { Id = "rbxassetid://75823730563514", Volume = 0.47 },
	Daily = { Id = "rbxassetid://121655823131597", Volume = 0.47 },
	RollTick = { Id = "rbxassetid://110241621796620", Volume = 0.22 },
	RollWin = { Id = "rbxassetid://108860335697727", Volume = 0.29 },

	-- ฐานของเรา
	Place = { Id = "rbxassetid://116459244427531", Volume = 0.24 },
	Done = { Id = "rbxassetid://118377663776578", Volume = 0.97 },
	Collect = { Id = "rbxassetid://107472428344582", Volume = 0.45 },
	Clear = { Id = "rbxassetid://77116881453529", Volume = 0.35 },
	Dig = { Id = "rbxassetid://108695197771268", Volume = 0.29 },
	Research = { Id = "rbxassetid://137324771581710", Volume = 1.15 },
	ArmyReady = { Id = "rbxassetid://134341816367742", Volume = 0.19 },
	Campfire = { Id = "rbxassetid://91800512120860", Volume = 0.88 },

	-- การรบ
	RaidFound = { Id = "rbxassetid://103118737507214", Volume = 0.21 },
	Countdown = { Id = "rbxassetid://109497199170304", Volume = 1.17 },
	Deploy = { Id = "rbxassetid://103067653005517", Volume = 0.19 },
	HeroDeploy = { Id = "rbxassetid://109921123336402", Volume = 0.21 },
	Summon = { Id = "rbxassetid://87972779344176", Volume = 0.73 },
	Hit = { Id = "rbxassetid://127175973495454", Volume = 0.16 },
	Blast = { Id = "rbxassetid://97141838844138", Volume = 0.15 },
	Collapse = { Id = "rbxassetid://132584959609717", Volume = 0.21 },
	Died = { Id = "rbxassetid://114304049202741", Volume = 0.79 },

	-- ชื่อเดียวกับ Look ใน BuildingConfig, UnitConfig และ SkillConfig
	Arrow = { Id = "rbxassetid://137821237584701", Volume = 0.11 },
	Cannon = { Id = "rbxassetid://115467503737972", Volume = 0.19 },
	Mortar = { Id = "rbxassetid://92464736039968", Volume = 0.31 },
	Magic = { Id = "rbxassetid://133836910744455", Volume = 0.35 },
	Zap = { Id = "rbxassetid://126368043768780", Volume = 0.31 },
	Beam = { Id = "rbxassetid://73028312467787", Volume = 0.39, Gap = 0.5 },
	Gust = { Id = "rbxassetid://80008580198870", Volume = 0.19 },
	Spell = { Id = "rbxassetid://110540278008734", Volume = 0.43 }, -- สกิลที่ไม่มี Look
	Lightning = { Id = "rbxassetid://107111951032361", Volume = 0.49 },
	Healing = { Id = "rbxassetid://110281459714619", Volume = 0.33 },
	Rage = { Id = "rbxassetid://84464121686173", Volume = 0.31 },
	Frost = { Id = "rbxassetid://123032977179656", Volume = 0.37 },
	Shield = { Id = "rbxassetid://105994509169428", Volume = 0.28 },
	Meteor = { Id = "rbxassetid://129123675532863", Volume = 0.28, Start = 1.2 }, -- ในภาพตกถึงพื้นใน 0.3 วินาที

	-- เพลง
	VillageMusic = { Id = "rbxassetid://130798061006308", Volume = 0.12, Scene = "Home" },
	VillageAmbience = { Id = "rbxassetid://122892461819037", Volume = 1.68, Scene = "Home" },
	BattleMusic = { Id = "rbxassetid://74971266198949", Volume = 0.11, Scene = "Battle" },
}

local Sounds = {}
local instances: { [string]: Sound } = {}
for name, data in SOUNDS do
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = data.Id
	sound.Volume = if data.Scene then 0 else data.Volume
	sound.TimePosition = data.Start or 0
	sound.Looped = data.Scene ~= nil
	sound.Parent = SoundService -- โหลดไว้ก่อน ครั้งแรกที่ดังจะได้ไม่ช้า
	instances[name] = sound
end

local playedAt: { [string]: number } = {}
function Sounds.play(name: string)
	local sound: Sound? = instances[name]
	if not sound then
		warn(`[Sounds] There is no sound called {name}`)
		return
	end
	if os.clock() - (playedAt[name] or 0) >= (SOUNDS[name].Gap or MIN_GAP) then
		playedAt[name] = os.clock()
		SoundService:PlayLocalSound(sound)
	end
end

-- เพลงของฉากนี้ค่อยๆ ดังขึ้น ของฉากอื่นค่อยๆ เงียบแล้วหยุด; nil = เงียบทั้งหมด
local current: string? = nil
function Sounds.scene(scene: string?)
	if scene == current then
		return
	end
	local before = current
	current = scene
	for name, data in SOUNDS do
		local sound = instances[name]
		if data.Scene and data.Scene == scene then
			sound:Play() -- เริ่มใหม่จากต้นเพลง
			TweenService:Create(sound, FADE, { Volume = data.Volume }):Play()
		elseif data.Scene and data.Scene == before then
			local fade = TweenService:Create(sound, FADE, { Volume = 0 })
			fade.Completed:Connect(function()
				if current ~= data.Scene then
					sound:Stop()
				end
			end)
			fade:Play()
		end
	end
end

-- เสียงกองไฟที่ติดไปกับ part: ยิ่งกล้องไกลยิ่งเบา และเงียบเมื่อ part ถูกเอาออกจากโลก
function Sounds.campfire(part: BasePart)
	local sound = instances.Campfire:Clone()
	sound.Looped = true
	sound.RollOffMode = Enum.RollOffMode.Linear
	sound.RollOffMinDistance = 30 -- stud: กล้องซูมได้ 30 ถึง 130
	sound.RollOffMaxDistance = 120
	sound.AncestryChanged:Connect(function()
		sound:Stop()
		if sound:IsDescendantOf(workspace) then
			sound:Play()
		end
	end)
	sound.Parent = part
end

return Sounds
