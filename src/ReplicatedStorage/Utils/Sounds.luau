--!strict
-- เสียงทั้งเกม (ฝั่ง client เท่านั้น): Sounds.play("Place")
-- ตอนนี้ยืมไฟล์ที่ติดมากับ Roblox; มีเสียงของตัวเองแล้วใส่ "rbxassetid://เลข" แทนในตารางนี้ที่เดียว
-- id ที่ไม่มีจริงแค่เงียบและเตือนใน Output เกมไม่พัง
local SoundService = game:GetService("SoundService")

type SoundData = { Id: string, Volume: number?, Speed: number? }

local MIN_GAP = 0.08 -- วินาที: ทหาร 50 ตัวตีพร้อมกันให้ดังเท่าไม่กี่ตัว
local VOLUME = 0.4

local SOUNDS: { [string]: SoundData } = {
	-- หน้าจอ
	Click = { Id = "rbxasset://sounds/clickfast.mp3", Volume = 0.25 },
	Notice = { Id = "rbxasset://sounds/switch.mp3" },
	Win = { Id = "rbxasset://sounds/victory.mp3" },
	Lose = { Id = "rbxasset://sounds/bass.mp3" },
	Star = { Id = "rbxasset://sounds/electronicpingshort.mp3", Speed = 1.2 },
	Daily = { Id = "rbxasset://sounds/electronicpingshort.mp3", Speed = 1.4 },

	-- ฐานของเรา
	Place = { Id = "rbxasset://sounds/snap.mp3" },
	Done = { Id = "rbxasset://sounds/electronicpingshort.mp3" },
	Collect = { Id = "rbxasset://sounds/electronicpingshort.mp3", Speed = 1.6 },
	Clear = { Id = "rbxasset://sounds/collide.mp3", Speed = 0.8 },
	Dig = { Id = "rbxasset://sounds/collide.mp3", Speed = 1.5 },
	Research = { Id = "rbxasset://sounds/electronicpingshort.mp3", Speed = 0.6 },
	ArmyReady = { Id = "rbxasset://sounds/electronicpingshort.mp3", Speed = 0.8 },

	-- การรบ
	Deploy = { Id = "rbxasset://sounds/unsheath.mp3" },
	Summon = { Id = "rbxasset://sounds/electronicpingshort.mp3", Volume = 0.25, Speed = 0.4 },
	Spell = { Id = "rbxasset://sounds/electronicpingshort.mp3", Speed = 0.5 },
	Hit = { Id = "rbxasset://sounds/swordslash.mp3", Volume = 0.2 },
	Shot = { Id = "rbxasset://sounds/Rubber band sling shot.mp3", Volume = 0.2 },
	Blast = { Id = "rbxasset://sounds/collide.mp3" },
	Collapse = { Id = "rbxasset://sounds/collide.mp3", Speed = 0.6 },
	Died = { Id = "rbxasset://sounds/splat.mp3", Volume = 0.3 },
}

local Sounds = {}
local instances: { [string]: Sound } = {}
for name, data in SOUNDS do
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = data.Id
	sound.Volume = data.Volume or VOLUME
	sound.PlaybackSpeed = data.Speed or 1
	instances[name] = sound
end

local playedAt: { [string]: number } = {}
function Sounds.play(name: string)
	local sound: Sound? = instances[name]
	if not sound then
		warn(`[Sounds] There is no sound called {name}`)
		return
	end
	if os.clock() - (playedAt[name] or 0) >= MIN_GAP then
		playedAt[name] = os.clock()
		SoundService:PlayLocalSound(sound)
	end
end

return Sounds
