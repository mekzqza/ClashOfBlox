--!strict
--[[
	CombatEffects: every battle and village effect. Use it on the client only.
	These are pictures. The server still decides who is hit, healed, made stronger or robbed.
	Effects.attack chooses the picture of an attack; the rest is called where it happens.
	The arrows and the sword light are models in Assets.VFX. Without them those two draw nothing.

	Attacks
		shootArrow(4, from, target, { offset = Vector3.new(0, 3, 0) })
		shootBall("Cannon", from, target, { onHit = ... })     -- "Cannon", "Mortar" or "Magic"
		zap(from, target)
		local stop = beam(from, target)                        -- call stop() to end it
		gust(CFrame.lookAt(mouth, target), { length = 18 })
		slash(attacker:GetPivot() * CFrame.new(0, 3, 0), { tilt = 45 })
		hit(position)
		explode(position, { radius = 6 })
	Spells
		castSpell("Rage", position, { radius = 10, time = 6, units = function() return workspace.Troops:GetChildren() end })
	Moments
		loot("Crystals", building, { pieces = 5, to = attacker }) -- or "Aethers"
		collapse(building)   deploy(troop)   defeat(troop)   levelUp(building)   victory(position)
		clear()                                                -- ends everything at once
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatEffects = {}

export type ArrowOptions = {
	speed: number?, -- studs per second, 70 if you leave it out
	time: number?, -- exact flight time in seconds; use this to match your battle simulation
	arc: number?, -- how high the arrow rises above a straight line, in studs
	offset: Vector3?, -- added to the target's position, for example to aim at the chest
	onHit: (() -> ())?,
}
export type SlashOptions = {
	tilt: number?, -- 0 = right to left, 45 = top right to bottom left, 90 = top to bottom, 180 = left to right
	size: number?, -- 1 = reaches 5 studs from the centre
	time: number?, -- seconds, 0.3 if you leave it out
	color: Color3?, -- colour of the blade of light; the bright edge stays white
}
export type ExplosionOptions = {
	radius: number?, -- studs, 6 if you leave it out
	inAir: boolean?, -- true = no ring and no burn mark on the ground, for example for a sky mine
}
export type SpellOptions = {
	radius: number?, -- studs, 10 if you leave it out
	time: number?, -- seconds the circle stays, 6 if you leave it out (Lightning: 1.4)
	units: (() -> { Instance })?, -- returns the models that can be affected
	strikes: number?, -- Lightning only: how many bolts, 5 if you leave it out
	noBottle: boolean?, -- true = the circle opens at once, for a hero who casts it on the spot
	onEnter: ((unit: Model) -> ())?, -- a unit walks into the circle
	onLeave: ((unit: Model) -> ())?, -- a unit walks out, or the spell ends
	onStrike: ((position: Vector3, unit: Model?) -> ())?, -- Lightning only: a bolt lands
}
type Target = Vector3 | PVInstance
export type BallOptions = {
	speed: number?, -- studs per second
	time: number?, -- exact flight time in seconds; use this to match your battle simulation
	arc: number?, -- how high it rises above a straight line, in studs
	offset: Vector3?, -- added to the target's position, for example to aim at the chest
	radius: number?, -- size of the splash
	inAir: boolean?, -- true = no ring and no burn mark on the ground; a cannonball does this by itself
	onHit: (() -> ())?,
}
export type ZapOptions = { offset: Vector3?, color: Color3? }
export type BeamOptions = {
	offset: Vector3?,
	time: number?, -- seconds; without it the beam goes on until you stop it
	heatTime: number?, -- seconds until it is at its strongest, 3 if you leave it out
}
export type GustOptions = { length: number?, width: number? }
export type LootOptions = {
	pieces: number?, -- how many come out, 5 if you leave it out; use about 16 when the building breaks
	to: Target?, -- a model or a place that collects them, for example the attacker
	gui: GuiObject?, -- or a part of your screen, for example the crystal counter
	onCollect: ((piece: number, pieces: number) -> ())?, -- one piece arrives
}

local ARROW_SPEED = 70
local ARROW_HALF = 1.6 -- from the middle of the arrow to its tip
local STICK_TIME = 0.35 -- seconds the arrow stays in the target
local SLASH_TIME = 0.3
local BOTTLE_TIME = 0.35 -- seconds the spell bottle falls before the circle opens
local CHECK_TIME = 0.1 -- how often a spell looks for units in its circle
local MAX_LOOT = 80 -- the most loot pieces on the map; when many troops attack, each hit drops fewer
local MAX_PARTS = 600 -- when more parts than this are in use, new bursts are drawn with a third of their pieces
local MAX_AURAS = 40 -- the most units that all spells together decorate, so big battles stay fast
local FAR_AWAY = CFrame.new(0, 10000, 0) -- up, because Roblox removes parts that are far below the map

local PLASTIC, NEON = Enum.Material.SmoothPlastic, Enum.Material.Neon
local WHITE = Color3.new(1, 1, 1)
local YELLOW, CREAM = Color3.fromRGB(255, 216, 40), Color3.fromRGB(255, 244, 170)
local ORANGE, RED = Color3.fromRGB(255, 140, 40), Color3.fromRGB(230, 70, 36)
local SMOKE, SMOKE_LIGHT, BURNT = Color3.fromRGB(74, 72, 88), Color3.fromRGB(116, 114, 132), Color3.fromRGB(40, 34, 40)

type Look = { main: Color3, light: Color3, dark: Color3 }
local LOOKS: { [string]: Look } = {
	Healing = {
		main = Color3.fromRGB(60, 230, 110),
		light = Color3.fromRGB(190, 255, 190),
		dark = Color3.fromRGB(24, 170, 84),
	},
	Rage = {
		main = Color3.fromRGB(176, 60, 255),
		light = Color3.fromRGB(255, 130, 220),
		dark = Color3.fromRGB(112, 24, 196),
	},
	Lightning = { main = YELLOW, light = CREAM, dark = Color3.fromRGB(240, 160, 30) },
	Frost = {
		main = Color3.fromRGB(110, 200, 255),
		light = Color3.fromRGB(232, 250, 255),
		dark = Color3.fromRGB(60, 130, 220),
	},
	Shield = {
		main = Color3.fromRGB(255, 206, 84),
		light = Color3.fromRGB(255, 246, 204),
		dark = Color3.fromRGB(222, 150, 40),
	},
}

local LOOT: { [string]: Look } = {
	Crystals = {
		main = Color3.fromRGB(44, 150, 255),
		light = Color3.fromRGB(150, 232, 255),
		dark = Color3.fromRGB(20, 96, 214),
	},
	Aethers = {
		main = Color3.fromRGB(214, 84, 255),
		light = Color3.fromRGB(255, 196, 255),
		dark = Color3.fromRGB(150, 40, 220),
	},
	Moonstones = {
		main = Color3.fromRGB(196, 204, 255),
		light = Color3.fromRGB(246, 246, 255),
		dark = Color3.fromRGB(120, 124, 220),
	},
	Gems = {
		main = Color3.fromRGB(50, 205, 100),
		light = Color3.fromRGB(180, 255, 190),
		dark = Color3.fromRGB(20, 140, 70),
	},
}

local sin, cos, pi, clamp = math.sin, math.cos, math.pi, math.clamp

--[[ fast at first, then slower ]]
local function slowDown(u: number): number
	return 1 - (1 - u) ^ 3
end

local function chance(low: number, high: number): number
	return low + (high - low) * math.random()
end

--[[ ================ parts and models wait here to be used again ================ ]]

local holder: Folder? = nil
local spareModels: { [string]: { Model } } = {}
local spareParts: { [string]: { BasePart } } = {}
local partsInUse = 0

local function getHolder(): Folder
	if not holder then
		local folder = Instance.new("Folder")
		folder.Name = "CombatEffectsInUse"
		folder.Parent = workspace:FindFirstChild("Pool") or workspace
		holder = folder
	end
	return holder :: Folder
end

local function findTemplate(...: string): Model?
	local found: Instance? = ReplicatedStorage:FindFirstChild("Assets")
	for _, name in { "VFX", ... } do
		found = found and found:FindFirstChild(name)
	end
	return found :: Model?
end

local function takeModel(template: Model): Model
	local spare = spareModels[template.Name]
	local model: Model? = spare and table.remove(spare)
	if model then
		return model
	end
	local new = template:Clone()
	new.Parent = getHolder()
	return new
end

local function giveModel(template: Model, model: Model)
	(model.PrimaryPart :: BasePart).CFrame = FAR_AWAY
	spareModels[template.Name] = spareModels[template.Name] or {}
	table.insert(spareModels[template.Name], model)
end

--[[ shape is "Block", "Ball", "Cylinder" or "Corner" (a corner wedge: one sharp point) ]]
local function takePart(shape: string, color: Color3, material: Enum.Material?): BasePart
	local spare = spareParts[shape]
	local part = spare and table.remove(spare)
	if not part then
		local new: any = Instance.new(if shape == "Corner" then "CornerWedgePart" else "Part")
		new.Name = shape
		if shape ~= "Corner" then
			new.Shape = (Enum.PartType :: any)[shape]
		end
		new.Size = Vector3.one
		new.CFrame = FAR_AWAY
		new.Anchored = true
		new.CanCollide = false
		new.CanQuery = false
		new.CanTouch = false
		new.CastShadow = false
		new.Transparency = 1
		new.Parent = getHolder()
		part = new
	end
	partsInUse += 1
	local ready = part :: BasePart
	ready.Color = color
	ready.Material = material or NEON
	return ready
end

local function giveParts(parts: { BasePart })
	partsInUse -= #parts
	for _, part in parts do
		part.Transparency = 1
		part.CFrame = FAR_AWAY
		local shape = part.Name
		spareParts[shape] = spareParts[shape] or {}
		table.insert(spareParts[shape], part)
	end
end

--[[ ================ one loop moves every effect ================ ]]

--[[ step gets the time and returns false when the effect is over ]]
type Effect = { step: (now: number) -> boolean, finish: () -> () }

local active: { Effect } = {}
local connection: RBXScriptConnection? = nil
local moved: { BasePart }, places: { CFrame } = {}, {}

local function move(part: BasePart, place: CFrame)
	table.insert(moved, part)
	table.insert(places, place)
end

local function put(part: BasePart, place: CFrame, size: Vector3, clear: number)
	if clear >= 0.99 or size.X < 0.02 then
		part.Transparency = 1
		return
	end
	part.Size = size
	part.Transparency = clear
	move(part, place)
end

local function update()
	local now = os.clock()
	table.clear(moved)
	table.clear(places)
	for i = #active, 1, -1 do
		local effect = active[i]
		if not effect.step(now) then
			active[i] = active[#active]
			active[#active] = nil
			effect.finish()
		end
	end
	workspace:BulkMoveTo(moved, places, Enum.BulkMoveMode.FireCFrameChanged)
	if #active == 0 and connection then
		connection:Disconnect()
		connection = nil
	end
end

local function run(step: (now: number) -> boolean, finish: () -> ())
	table.insert(active, { step = step, finish = finish })
	if not connection then
		connection = RunService.PreRender:Connect(update)
	end
end

--[[ ends everything at once, for example when the battle is over; onHit and the like are not called any more ]]
function CombatEffects.clear()
	for _, effect in active do
		effect.finish()
	end
	table.clear(active)
end

--[[ a burst is a list of pieces that each live for a short time; look(u) says how a piece looks, u goes from 0 to 1 ]]
type Piece = { part: BasePart, delay: number, life: number, look: (u: number) -> (CFrame, Vector3, number) }

local function burst(all: { Piece })
	local pieces = all
	if partsInUse > MAX_PARTS then
		pieces = {}
		local extra = {}
		for k, piece in all do
			if k % 3 == 1 then
				table.insert(pieces, piece)
			else
				table.insert(extra, piece.part)
			end
		end
		giveParts(extra)
	end
	local started = os.clock()
	run(function(now)
		local alive = false
		for _, piece in pieces do
			local u = (now - started - piece.delay) / piece.life
			if u < 1 then
				alive = true
			end
			if u >= 0 and u < 1 then
				put(piece.part, piece.look(u))
			else
				piece.part.Transparency = 1
			end
		end
		return alive
	end, function()
		local parts = {}
		for _, piece in pieces do
			table.insert(parts, piece.part)
		end
		giveParts(parts)
	end)
end

--[[ ================ small building blocks ================ ]]

--[[ a ring of blocks that grows on the ground ]]
local function addRing(
	pieces: { Piece },
	centre: Vector3,
	radius: number,
	count: number,
	color: Color3,
	delay: number,
	life: number
)
	for k = 0, count - 1 do
		local turn = CFrame.new(centre) * CFrame.Angles(0, k * 2 * pi / count, 0)
		table.insert(pieces, {
			part = takePart("Block", color),
			delay = delay,
			life = life,
			look = function(u)
				local r = radius * slowDown(u)
				local thick = radius * 0.09 * (1 - u) + 0.05
				return turn * CFrame.new(0, 0.2 + thick / 2, -r),
					Vector3.new(2 * r * math.tan(pi / count) + 0.05, thick, thick * 1.6),
					u * u
			end,
		})
	end
end

--[[ small pieces that fly out and fall down ]]
local function addDebris(
	pieces: { Piece },
	centre: Vector3,
	count: number,
	speed: number,
	size: number,
	colors: { Color3 },
	material: Enum.Material,
	life: number,
	floor: number?
)
	for k = 1, count do
		local angle = (k + chance(-0.3, 0.3)) * 2 * pi / count
		local out = speed * chance(0.6, 1)
		local velocity = Vector3.new(cos(angle) * out, speed * chance(0.9, 1.5), sin(angle) * out)
		local spin, big = chance(6, 14), size * chance(0.6, 1.2)
		table.insert(pieces, {
			part = takePart("Block", colors[(k - 1) % #colors + 1], material),
			delay = 0,
			life = life * chance(0.8, 1),
			look = function(u)
				local t = u * life
				local place = centre + velocity * t - Vector3.new(0, speed * 1.9 / life * t * t, 0)
				place = Vector3.new(place.X, math.max(place.Y, (floor or centre.Y) + big / 2), place.Z)
				return CFrame.new(place) * CFrame.Angles(t * spin, k, t * spin * 0.7),
					Vector3.one * big * (1 - u ^ 4),
					0
			end,
		})
	end
end

--[[ a ball of light that appears and is gone at once ]]
local function addFlash(pieces: { Piece }, centre: Vector3, width: number, color: Color3, life: number)
	table.insert(pieces, {
		part = takePart("Ball", color),
		delay = 0,
		life = life,
		look = function(u)
			return CFrame.new(centre),
				Vector3.one * width * slowDown(math.min(u * 2.2, 1)),
				0.05 + 0.95 * clamp((u - 0.35) / 0.65, 0, 1)
		end,
	})
end

--[[ a dark mark on the ground ]]
local function addBurn(pieces: { Piece }, centre: Vector3, width: number, life: number)
	for k = 0, 1 do
		local place = CFrame.new(centre + Vector3.new(0, 0.04 + k * 0.01, 0))
			* CFrame.Angles(0, k * pi / 4 + centre.X, 0)
		table.insert(pieces, {
			part = takePart("Block", BURNT, PLASTIC),
			delay = 0.06,
			life = life,
			look = function(u)
				return place, Vector3.new(width, 0.06, width), 0.35 + 0.65 * u * u
			end,
		})
	end
end

--[[ numbers that look random but are the same every time for the same input ]]
local function mixed(a: number, b: number): number
	return (sin(a * 12.9898 + b * 78.233) * 43758.5453) % 1
end

--[[ ================ explosion and hit ================ ]]

function CombatEffects.explode(position: Vector3, options: ExplosionOptions?)
	local o: ExplosionOptions = options or {}
	local radius = o.radius or 6
	local small = radius < 4 -- small explosions happen often, so they use fewer parts
	local middle = position + Vector3.new(0, radius * 0.25, 0)
	local pieces: { Piece } = {}

	addFlash(pieces, middle, radius * 1.5, CREAM, 0.22)

	--[[ fire: blocks that rush out, turn and shrink; the yellow ones stay inside ]]
	for k = 1, if small then 7 else 11 do
		local angle, lift = k * 2.4, chance(-0.05, 1)
		local flat = math.sqrt(math.max(0, 1 - lift * lift))
		local direction = Vector3.new(cos(angle) * flat, lift, sin(angle) * flat)
		local inside = k % 3 == 0
		local reach = radius * (if inside then 0.3 else chance(0.45, 0.68))
		local size = radius * (if inside then 0.62 else chance(0.4, 0.55))
		local color = if inside then YELLOW elseif k % 3 == 1 then ORANGE else RED
		table.insert(pieces, {
			part = takePart("Block", color),
			delay = 0.02,
			life = chance(0.38, 0.52),
			look = function(u)
				local big = size * math.min(1, u * 7) * (1 - u ^ 2.2)
				return CFrame.new(middle + direction * reach * slowDown(u) + Vector3.new(0, radius * 0.2 * u, 0))
					* CFrame.Angles(k + u * 2, k * 2, u * 3),
					Vector3.one * big,
					0
			end,
		})
	end

	--[[ smoke: rises slowly after the fire ]]
	local puffs = if small then 4 else 8
	for k = 1, puffs do
		local angle = k * 2 * pi / puffs + chance(-0.3, 0.3)
		local out, size, rise = radius * chance(0.2, 0.55), radius * chance(0.3, 0.46), radius * chance(0.5, 1)
		table.insert(pieces, {
			part = takePart("Block", if k % 2 == 0 then SMOKE else SMOKE_LIGHT, PLASTIC),
			delay = 0.14 + chance(0, 0.1),
			life = chance(0.8, 1.15),
			look = function(u)
				local big = size * math.min(1, 0.4 + u * 3) * (1 - u ^ 3)
				return CFrame.new(
					middle
						+ Vector3.new(
							cos(angle) * out * (1 + u * 0.5),
							rise * slowDown(u),
							sin(angle) * out * (1 + u * 0.5)
						)
				) * CFrame.Angles(k + u, k * 3 + u, u),
					Vector3.one * big,
					0.1 + 0.5 * u
			end,
		})
	end

	if not o.inAir then
		addRing(pieces, position, radius, 14, CREAM, 0, 0.4)
		addBurn(pieces, position, radius * 0.95, 2.2)
	end
	addDebris(
		pieces,
		position,
		if small then 4 else 8,
		radius * 1.7,
		radius * 0.11,
		{ BURNT, SMOKE, ORANGE },
		PLASTIC,
		0.8,
		if o.inAir then position.Y - 50 else nil
	)
	burst(pieces)
end

--[[ a small star of light where a sword or an arrow lands ]]
function CombatEffects.hit(position: Vector3, color: Color3?)
	local pieces: { Piece } = {}
	addFlash(pieces, position, 1.5, WHITE, 0.16)
	for k = 1, 8 do
		local turn = CFrame.new(position) * CFrame.Angles(chance(-0.7, 0.7), k * 2 * pi / 8, 0)
		local long = chance(1.1, 1.9)
		table.insert(pieces, {
			part = takePart("Block", if k % 2 == 0 then WHITE else color or YELLOW),
			delay = 0,
			life = chance(0.16, 0.26),
			look = function(u)
				return turn * CFrame.new(0, 0, -0.4 - 1.9 * slowDown(u)),
					Vector3.new(0.17 * (1 - u), 0.17 * (1 - u), long * (1 - u)),
					0
			end,
		})
	end
	burst(pieces)
end

--[[ ================ loot ================ ]]

type LootPiece = {
	a: BasePart,
	b: BasePart,
	land: Vector3,
	high: number,
	delay: number,
	rest: number,
	turn: number,
	size: number,
	done: boolean,
}

local lootOnMap = 0
local POP, BOUNCE, FLY = 0.5, 0.24, 0.5 -- seconds for each part of the way

--[[ a point in front of the camera that is exactly behind this part of the screen ]]
local function behindGui(gui: GuiObject): Vector3
	local middle = gui.AbsolutePosition + gui.AbsoluteSize / 2
	local ray = (workspace.CurrentCamera :: Camera):ScreenPointToRay(middle.X, middle.Y)
	return ray.Origin + ray.Direction * 10
end

--[[
	Call this each time a crystal or Aether building is hit.
	building is its model (or a place on the ground). kind is "Crystals", "Aethers" or "Gems".
	Without to and gui, the pieces fly up and disappear.
]]
function CombatEffects.loot(kind: string, building: Model | Vector3, options: LootOptions?)
	local o: LootOptions = options or {}
	local look = LOOT[kind]
	assert(look, `There is no loot called {kind}`)

	--[[ pieces come out of the middle of the building and land just outside it ]]
	local from: Vector3, ground: number, spread: number
	if typeof(building) == "Vector3" then
		from, ground, spread = building + Vector3.new(0, 2.5, 0), building.Y, 3.5
	else
		local box, size = building:GetBoundingBox()
		from = box.Position + Vector3.new(0, size.Y * 0.15, 0)
		ground = box.Position.Y - size.Y / 2
		spread = math.max(size.X, size.Z) / 2 + 1.2
	end

	local wanted = o.pieces or 5
	local count = math.max(1, math.min(wanted, MAX_LOOT - lootOnMap))
	lootOnMap += count

	--[[ a small burst where the pieces come out ]]
	local chips: { Piece } = {}
	addFlash(chips, from, 1.6 + math.min(wanted, 16) * 0.12, look.light, 0.2)
	addDebris(chips, from, 4 + math.floor(count / 3), 7, 0.28, { look.main, look.light }, NEON, 0.55, ground)
	burst(chips)

	local pieces: { LootPiece } = {}
	local firstAngle = chance(0, 2 * pi)
	for k = 1, count do
		local angle = firstAngle + k * 2.4 + chance(-0.3, 0.3) -- 2.4 spreads them evenly around
		local far = spread + chance(0, 1.6) + math.max(0, count - 6) * 0.08
		pieces[k] = {
			a = takePart(
				if kind == "Crystals" then "Corner" else "Ball",
				if kind == "Crystals" then look.light else look.main
			),
			b = takePart(
				if kind == "Crystals" then "Corner" else "Block",
				if kind == "Crystals" then look.main else look.light
			),
			land = Vector3.new(from.X + cos(angle) * far, ground + 0.75, from.Z + sin(angle) * far),
			high = chance(2.2, 4.2),
			delay = (k - 1) * math.min(0.035, 0.3 / count),
			rest = chance(0.12, 0.3) + k * 0.03,
			turn = chance(0, 6),
			size = chance(1.05, 1.4),
			done = false,
		}
	end

	local function goal(land: Vector3): Vector3
		if o.gui then
			return behindGui(o.gui)
		elseif typeof(o.to) == "Vector3" then
			return o.to
		elseif o.to and (o.to :: PVInstance).Parent then
			return (o.to :: PVInstance):GetPivot().Position + Vector3.new(0, 3, 0)
		end
		return land + Vector3.new(0, 9, 0)
	end

	local function draw(p: LootPiece, place: CFrame, size: number)
		if kind == "Crystals" then
			--[[ a long point up and a short point down ]]
			put(p.b, place * CFrame.new(0, 0.5 * size, 0), Vector3.new(0.85, 1.15, 0.85) * size, 0)
			put(
				p.a,
				place * CFrame.new(0, -0.35 * size, 0) * CFrame.Angles(pi, 0, 0),
				Vector3.new(0.85, 0.6, 0.85) * size,
				0
			)
		else
			--[[ a round drop with a pointed top ]]
			put(p.a, place * CFrame.new(0, -0.1 * size, 0), Vector3.one * 0.95 * size, 0)
			put(
				p.b,
				place * CFrame.new(0, 0.34 * size, 0) * CFrame.Angles(0.615, 0, pi / 4),
				Vector3.one * 0.44 * size,
				0
			)
		end
	end

	local started = os.clock()
	local lastGoal: { [LootPiece]: Vector3 } = {}
	run(function(now)
		local alive = false
		for k, p in pieces do
			if p.done then
				continue
			end
			alive = true
			local t = now - started - p.delay
			if t < 0 then
				continue
			end
			local spin = CFrame.Angles(0, p.turn + t * 4, 0)
			if t < POP then
				--[[ out of the building and down to the ground ]]
				local u = t / POP
				local place = from:Lerp(p.land, u) + Vector3.new(0, 4 * p.high * u * (1 - u), 0)
				draw(p, CFrame.new(place) * spin * CFrame.Angles(u * 2 * pi, 0, 0), p.size * math.min(1, 0.3 + u * 3))
			elseif t < POP + BOUNCE then
				local u = (t - POP) / BOUNCE
				draw(p, CFrame.new(p.land + Vector3.new(0, 4 * 0.9 * u * (1 - u), 0)) * spin, p.size)
			elseif t < POP + BOUNCE + p.rest then
				draw(p, CFrame.new(p.land + Vector3.new(0, 0.12 * sin((t - POP - BOUNCE) * 9), 0)) * spin, p.size)
			else
				--[[ slow start, then faster and faster to the one who collects it ]]
				local u = (t - POP - BOUNCE - p.rest) / FLY
				local place = goal(p.land)
				if o.to and typeof(o.to) ~= "Vector3" and not (o.to :: PVInstance).Parent then
					place = lastGoal[p] or place -- the collector is gone: finish the way
				end
				lastGoal[p] = place
				if u >= 1 then
					p.done = true
					p.a.Transparency = 1
					p.b.Transparency = 1
					lootOnMap -= 1
					if not o.gui then
						local spark: { Piece } = {}
						addFlash(spark, place, 1.1, look.light, 0.14)
						burst(spark)
					end
					if o.onCollect then
						task.spawn(o.onCollect, k, count)
					end
					continue
				end
				local e = u * u
				local rise = if o.gui then 0 else (place - p.land).Magnitude * 0.22
				local middle = p.land:Lerp(place, e) + Vector3.new(0, rise * sin(pi * e), 0)
				local size = p.size * (1 - 0.45 * e)
				if o.gui then
					--[[ keep the same size on the screen while it comes closer ]]
					local eye = (workspace.CurrentCamera :: Camera).CFrame.Position
					size *= (middle - eye).Magnitude / math.max(1, (p.land - eye).Magnitude)
				end
				draw(p, CFrame.new(middle) * spin, size)
			end
		end
		return alive
	end, function()
		local parts = {}
		for _, p in pieces do
			lootOnMap -= if p.done then 0 else 1
			table.insert(parts, p.a)
			table.insert(parts, p.b)
		end
		giveParts(parts)
	end)
end

--[[ ================ cannonball, mortar shell, magic ball ================ ]]

type Ball = { speed: number, arc: number, high: number, size: number, tail: number, fixed: boolean }
local BALLS: { [string]: Ball } = {
	Cannon = { speed = 95, arc = 0.03, high = 0, size = 1.7, tail = 6, fixed = false },
	Mortar = { speed = 20, arc = 0.32, high = 7, size = 2.2, tail = 9, fixed = true }, -- lands where the target was when it was shot
	Magic = { speed = 52, arc = 0.05, high = 0.5, size = 2.1, tail = 8, fixed = false },
}

type Finder = () -> Vector3? -- where the target is now; nil = it is gone

--[[ returns a function that gives the place of a target now; when the target is gone, its last place ]]
local function follow(target: Target | Finder, offset: Vector3?, fixed: boolean?): () -> (Vector3, boolean)
	local add = offset or Vector3.zero
	if typeof(target) == "function" then
		local seen = target() or Vector3.zero
		return function()
			local now = target()
			seen = now or seen
			return seen + add, now ~= nil
		end
	end
	local last = (if typeof(target) == "Vector3" then target else target:GetPivot().Position) + add
	if typeof(target) == "Vector3" or fixed then
		return function()
			return last, true
		end
	end
	return function()
		if target.Parent then
			last = target:GetPivot().Position + add
			return last, true
		end
		return last, false
	end
end

--[[ a frame in the middle of a and b that looks at b ]]
local function between(a: Vector3, b: Vector3): CFrame
	local line = b - a
	local steep = math.abs(line.X) + math.abs(line.Z) < math.abs(line.Y) * 0.05
	return CFrame.lookAt((a + b) / 2, b, if steep then Vector3.xAxis else Vector3.yAxis)
end

--[[ fire and smoke at the end of a barrel ]]
local function addMuzzle(pieces: { Piece }, from: Vector3, aim: Vector3, size: number)
	local look = between(from, from + aim).Rotation + from
	addFlash(pieces, from + aim * size * 0.4, size * 1.5, CREAM, 0.14)
	for k = 1, 6 do
		local turn = look * CFrame.Angles(0, 0, k * pi / 3) * CFrame.Angles(0.42, 0, 0)
		table.insert(pieces, {
			part = takePart("Block", if k % 2 == 0 then ORANGE else YELLOW),
			delay = 0,
			life = 0.16,
			look = function(u)
				return turn * CFrame.new(0, 0, -size * (0.5 + 1.1 * slowDown(u))),
					Vector3.new(0.34 * (1 - u), 0.34 * (1 - u), 1.3 * (1 - u)) * size,
					0
			end,
		})
	end
	for k = 1, 5 do
		local side = Vector3.new(chance(-0.6, 0.6), chance(0, 0.8), chance(-0.6, 0.6)) * size
		local far, big = chance(0.8, 2.2) * size, chance(0.7, 1.1) * size
		table.insert(pieces, {
			part = takePart("Block", SMOKE_LIGHT, PLASTIC),
			delay = 0.05,
			life = chance(0.45, 0.7),
			look = function(u)
				return CFrame.new(from + aim * far * slowDown(u) + side * u) * CFrame.Angles(k + u, k * 2, u),
					Vector3.one * big * math.min(1, u * 6) * (1 - u ^ 2),
					0.25 + 0.5 * u
			end,
		})
	end
end

local MAGIC, MAGIC_LIGHT = Color3.fromRGB(150, 74, 255), Color3.fromRGB(226, 180, 255)

--[[ the splash of a magic ball; also good for a wizard's attack ]]
function CombatEffects.magicBurst(position: Vector3, radius: number?)
	local size = radius or 4
	local pieces: { Piece } = {}
	addFlash(pieces, position, size * 1.1, MAGIC_LIGHT, 0.24)
	for k = 1, 12 do
		local angle, lift = k * 2.4, chance(-0.15, 0.9)
		local flat = math.sqrt(math.max(0, 1 - lift * lift))
		local turn = CFrame.lookAt(position, position + Vector3.new(cos(angle) * flat, lift, sin(angle) * flat))
		table.insert(pieces, {
			part = takePart("Block", if k % 3 == 0 then WHITE elseif k % 3 == 1 then MAGIC else MAGIC_LIGHT),
			delay = 0,
			life = chance(0.3, 0.45),
			look = function(u)
				local thick = size * 0.11 * (1 - u)
				return turn * CFrame.new(0, 0, -size * (0.15 + 0.85 * slowDown(u))) * CFrame.Angles(0, 0, pi / 4),
					Vector3.new(thick, thick, size * 0.42 * (1 - u)),
					0
			end,
		})
	end
	burst(pieces)
end

--[[ kind is "Cannon", "Mortar" or "Magic". The options are the same as for an arrow, plus radius for the splash ]]
function CombatEffects.shootBall(kind: string, from: Vector3, target: Target, options: BallOptions?)
	local o: BallOptions = options or {}
	local ball = BALLS[kind]
	assert(ball, `There is no ball called {kind}`)
	local magic = kind == "Magic"
	local place = follow(target, o.offset, ball.fixed)
	local first = place()
	local distance = (first - from).Magnitude
	local flight = math.max(o.time or distance / (o.speed or ball.speed), 0.05)
	local arc = o.arc or (distance * ball.arc + ball.high)
	local radius = o.radius or (if kind == "Mortar" then 6 elseif magic then 4 else 2.6)

	local function where(s: number): Vector3
		local goal = place()
		return from:Lerp(goal, s) + Vector3.new(0, 4 * arc * s * (1 - s), 0)
	end

	local start: { Piece } = {}
	if magic then
		addFlash(start, from, 2.6, MAGIC_LIGHT, 0.18)
	else
		addMuzzle(start, from, (where(0.04) - from).Unit, ball.size)
	end
	burst(start)

	local parts =
		{ takePart("Ball", if magic then MAGIC else Color3.fromRGB(58, 62, 82), if magic then NEON else PLASTIC) }
	table.insert(
		parts,
		if magic
			then takePart("Ball", WHITE)
			else takePart(
				"Block",
				if kind == "Mortar" then ORANGE else Color3.fromRGB(110, 116, 140),
				if kind == "Mortar" then NEON else PLASTIC
			)
	)
	for k = 1, ball.tail do
		table.insert(
			parts,
			takePart(
				"Block",
				if magic
					then (if k % 2 == 0 then MAGIC_LIGHT else MAGIC)
					elseif k < 3 and kind == "Mortar" then ORANGE
					else SMOKE_LIGHT,
				if magic or (k < 3 and kind == "Mortar") then NEON else PLASTIC
			)
		)
	end
	local shadow: BasePart? = nil
	if kind == "Mortar" then
		shadow = takePart("Cylinder", RED)
		table.insert(parts, shadow :: BasePart)
	end

	local started = os.clock()
	local landed = false
	run(function(now)
		local t = now - started
		local s = t / flight
		local size = ball.size
		if s < 1 then
			local at = CFrame.new(where(s)) * CFrame.Angles(t * 9, t * 5, 0)
			if magic then
				put(parts[1], at, Vector3.one * size, 0.25)
				put(parts[2], at, Vector3.one * size * 0.6, 0)
			else
				put(parts[1], at, Vector3.one * size, 0)
				put(
					parts[2],
					at,
					Vector3.new(size * 1.04, size * 0.24, size * 1.04) * (if kind == "Mortar" then 0.92 else 0.9),
					0
				)
			end
			if shadow then
				--[[ a red spot shows where it will land and gets bigger ]]
				put(
					shadow,
					CFrame.new(first + Vector3.new(0, 0.07, 0)) * CFrame.Angles(0, 0, pi / 2),
					Vector3.new(0.06, 2 * radius * (0.35 + 0.65 * s), 2 * radius * (0.35 + 0.65 * s)),
					0.72 - 0.3 * s
				)
			end
		elseif not landed then
			landed = true
			parts[1].Transparency = 1
			parts[2].Transparency = 1
			if shadow then
				shadow.Transparency = 1
			end
			local spot = place()
			if magic then
				CombatEffects.magicBurst(spot, radius)
			else
				CombatEffects.explode(
					spot,
					{ radius = radius, inAir = if o.inAir ~= nil then o.inAir else kind == "Cannon" }
				)
			end
			if o.onHit then
				task.spawn(o.onHit)
			end
		end
		--[[ the tail: the same way, a little later ]]
		local busy = s < 1
		for k = 1, ball.tail do
			local late = s - (k * 0.028 + 0.01) / flight
			local part = parts[2 + k]
			if late > 0 and late < 1 then
				busy = true
				local old = k / ball.tail
				local big = size * (if magic then 0.62 * (1 - old) + 0.08 else 0.5 + 0.35 * old)
				put(
					part,
					CFrame.new(where(late)) * CFrame.Angles(k + t * 3, k * 2, t * 2),
					Vector3.one * big,
					if magic then 0.15 + 0.6 * old else 0.3 + 0.62 * old
				)
			else
				part.Transparency = 1
			end
		end
		return busy
	end, function()
		giveParts(parts)
	end)
end

--[[ ================ electric zap ================ ]]

--[[ a quick flash of electricity from a tower to a target ]]
function CombatEffects.zap(from: Vector3, target: Target, options: ZapOptions?)
	local o: ZapOptions = options or {}
	local goal = follow(target, o.offset, true)()
	local color = o.color or Color3.fromRGB(64, 224, 255)
	local pieces: { Piece } = {}
	local distance = (goal - from).Magnitude
	local steps = clamp(math.floor(distance / 2.6), 4, 9)
	local side = between(from, goal)
	--[[ two shapes, one after the other, so the line jumps ]]
	for round = 0, 1 do
		local last = from
		for i = 1, steps do
			local s = i / steps
			local wide = if i == steps then 0 else 1.25
			local point = from:Lerp(goal, s)
				+ side.RightVector * chance(-wide, wide)
				+ side.UpVector * chance(-wide, wide)
			local place, long = between(last, point) * CFrame.Angles(0, 0, pi / 4), (point - last).Magnitude + 0.18
			last = point
			for layer = 1, 2 do
				table.insert(pieces, {
					part = takePart("Block", if layer == 1 then WHITE else color),
					delay = round * 0.1,
					life = if round == 0 then 0.1 else 0.18,
					look = function(u)
						local thick = (if layer == 1 then 0.22 else 0.55) * (1 - 0.5 * u)
						return place,
							Vector3.new(thick, thick, long),
							(if layer == 1 then 0 else 0.4) + (if round == 1 then 0.6 * u * u else 0)
					end,
				})
			end
		end
	end
	addFlash(pieces, from, 1.8, WHITE, 0.2)
	addFlash(pieces, goal, 2.4, color, 0.24)
	addDebris(pieces, goal, 7, 7, 0.24, { WHITE, color }, NEON, 0.4, goal.Y - 4)
	burst(pieces)
end

--[[ ================ fire beam ================ ]]

--[[ starts thin and yellow and gets thick and red. Returns a function that stops it. It also stops when the target is gone ]]
function CombatEffects.beam(from: Vector3, target: Target | Finder, options: BeamOptions?): () -> ()
	local o: BeamOptions = options or {}
	local place = follow(target, o.offset)
	local heatTime = o.heatTime or 3
	local parts =
		{ takePart("Block", WHITE), takePart("Block", YELLOW), takePart("Ball", CREAM), takePart("Ball", ORANGE) }
	for k = 1, 12 do
		table.insert(parts, takePart("Block", if k % 2 == 0 then YELLOW else ORANGE))
	end
	local started = os.clock()
	local stopped: number? = nil
	run(function(now)
		local t = now - started
		local goal, there = place()
		if not stopped and (not there or (o.time and t >= o.time)) then
			stopped = now
		end
		local fade = if stopped then 1 - (now - stopped) / 0.18 else math.min(1, t / 0.1)
		if stopped and fade <= 0 then
			return false
		end
		local heat = clamp(t / heatTime, 0, 1)
		local color = if heat < 0.5 then YELLOW:Lerp(ORANGE, heat * 2) else ORANGE:Lerp(RED, heat * 2 - 1)
		local line = between(from, goal)
		local long = (goal - from).Magnitude
		local thick = (0.22 + 0.75 * heat) * fade * (1 + 0.14 * sin(t * 38))
		put(parts[1], line, Vector3.new(thick * 0.5, thick * 0.5, long), 0)
		parts[2].Color = color
		put(parts[2], line * CFrame.Angles(0, 0, pi / 4 + t * 2), Vector3.new(thick * 1.15, thick * 1.15, long), 0.4)
		put(parts[3], CFrame.new(from), Vector3.one * thick * 1.9, 0.1)
		parts[4].Color = color
		put(parts[4], CFrame.new(goal), Vector3.one * (thick * 2.6 + 0.5 * fade), 0.3)
		--[[ five lights run along the beam, seven sparks jump off the target ]]
		for k = 1, 5 do
			local u = (t * 1.9 + k / 5) % 1
			put(
				parts[4 + k],
				line * CFrame.new(0, 0, long * (0.5 - u)) * CFrame.Angles(t * 7, 0, k + t * 9),
				Vector3.one * thick * 1.35,
				0.05
			)
		end
		for k = 1, 7 do
			local turn = t * 2.6 + k / 7
			local u, round = turn % 1, math.floor(turn)
			local angle, out = mixed(k, round) * 2 * pi, 1.2 + 2.2 * mixed(round, k)
			local spark = goal
				+ Vector3.new(cos(angle) * out * u, (2.6 + heat * 2) * u - 4.4 * u * u, sin(angle) * out * u)
			put(
				parts[9 + k],
				CFrame.new(spark) * CFrame.Angles(t * 8, k, 0),
				Vector3.one * (0.24 + 0.24 * heat) * (1 - u) * fade,
				0
			)
		end
		return true
	end, function()
		giveParts(parts)
	end)
	return function()
		stopped = stopped or os.clock()
	end
end

--[[ ================ wind ================ ]]

--[[ from is the mouth of the horn and looks where the wind goes ]]
function CombatEffects.gust(from: CFrame, options: GustOptions?)
	local o: GustOptions = options or {}
	local length, width = o.length or 18, o.width or 9
	local color = Color3.fromRGB(200, 244, 255)
	local pieces: { Piece } = {}
	--[[ four rings that fly forward and get wider ]]
	for wave = 0, 3 do
		for k = 0, 9 do
			table.insert(pieces, {
				part = takePart("Block", if k % 2 == 0 then WHITE else color),
				delay = wave * 0.13,
				life = 0.62,
				look = function(u)
					local r = 1.2 + (width / 2 - 1.2) * u
					local place = from
						* CFrame.new(0, 0, -length * u)
						* CFrame.Angles(0, 0, k * pi / 5 + wave * 0.3 + u * 1.6)
						* CFrame.new(0, r, 0)
					return place,
						Vector3.new(2 * pi * r / 10 * 0.62, 0.16, 0.5) * math.min(1, u * 8),
						0.15 + 0.85 * u * u
				end,
			})
		end
	end
	--[[ thin lines that curl around the middle ]]
	for k = 1, 14 do
		local angle, r = k * 2.4, chance(0.15, 0.45)
		table.insert(pieces, {
			part = takePart("Block", WHITE),
			delay = chance(0, 0.45),
			life = chance(0.4, 0.55),
			look = function(u)
				local place = from
					* CFrame.new(0, 0, -length * u)
					* CFrame.Angles(0, 0, angle + u * 3)
					* CFrame.new(0, (0.8 + width * u) * r, 0)
					* CFrame.Angles(0, -0.35, 0)
				return place, Vector3.new(0.12, 0.12, 3 * sin(pi * u) + 0.05), 0.2 + 0.4 * u
			end,
		})
	end
	burst(pieces)
end

--[[ ================ moments: building falls, troop arrives, troop is defeated, level up, victory ================ ]]

--[[ the middle of the bottom, half the width, and the height of a model or a place ]]
local function measure(thing: Model | Vector3, wide: number, high: number): (Vector3, number, number)
	if typeof(thing) == "Vector3" then
		return thing, wide, high
	end
	local box, size = thing:GetBoundingBox()
	return box.Position - Vector3.new(0, size.Y / 2, 0), math.max(size.X, size.Z) / 2, size.Y
end

--[[ dust and stones when a building breaks. Hide or change your building at the same moment ]]
function CombatEffects.collapse(building: Model | Vector3)
	local ground, half, high = measure(building, 6, 8)
	local pieces: { Piece } = {}
	local DUST, DUST_LIGHT = Color3.fromRGB(196, 180, 156), Color3.fromRGB(224, 212, 190)
	for k = 1, 16 do
		local angle = k * 2 * pi / 16 + chance(-0.15, 0.15)
		local outer = k % 2 == 0
		local out, big = half * (if outer then 1.15 else 0.45), half * chance(0.42, 0.62)
		local rise = high * (if outer then 0.12 else 0.5)
		table.insert(pieces, {
			part = takePart("Block", if k % 3 == 0 then DUST_LIGHT else DUST, PLASTIC),
			delay = chance(0, 0.12),
			life = chance(0.9, 1.4),
			look = function(u)
				local e = slowDown(u)
				local size = big * math.min(1, 0.3 + u * 5) * (1 - u ^ 2.4)
				return CFrame.new(
					ground
						+ Vector3.new(
							cos(angle) * out * (0.5 + 0.7 * e),
							size * 0.35 + rise * e,
							sin(angle) * out * (0.5 + 0.7 * e)
						)
				) * CFrame.Angles(k + u * 0.8, k * 2, u * 0.6),
					Vector3.one * size,
					0.08 + 0.4 * u
			end,
		})
	end
	addRing(pieces, ground, half * 1.7, 16, DUST_LIGHT, 0.04, 0.5)
	addDebris(pieces, ground + Vector3.new(0, high * 0.35, 0), 14, half * 1.35, half * 0.17, {
		Color3.fromRGB(88, 100, 131),
		Color3.fromRGB(62, 71, 97),
		Color3.fromRGB(98, 78, 222),
		Color3.fromRGB(132, 90, 60),
	}, PLASTIC, 1.1, ground.Y)
	--[[ stones that stay for a while and then sink into the ground ]]
	for k = 1, 10 do
		local angle, out = k * 2.4, half * 0.72 * math.sqrt(k / 10)
		local big = half * chance(0.2, 0.36) * (1.2 - 0.5 * k / 10)
		local turn = CFrame.Angles(chance(-0.4, 0.4), chance(0, 6), chance(-0.4, 0.4))
		table.insert(pieces, {
			part = takePart(
				"Block",
				if k % 4 == 0
					then Color3.fromRGB(84, 54, 40)
					elseif k % 2 == 0 then Color3.fromRGB(88, 100, 131)
					else Color3.fromRGB(62, 71, 97),
				PLASTIC
			),
			delay = 0.1,
			life = 3.6,
			look = function(u)
				local sink = big * 1.4 * clamp((u - 0.8) / 0.2, 0, 1)
				return CFrame.new(ground + Vector3.new(cos(angle) * out, big * 0.3 - sink, sin(angle) * out)) * turn,
					Vector3.new(big * 1.25, big, big) * math.min(1, u * 40),
					0
			end,
		})
	end
	addBurn(pieces, ground, half * 1.5, 3.8)
	burst(pieces)
end

--[[ light when a troop is placed on the map ]]
function CombatEffects.deploy(troop: Model | Vector3, color: Color3?)
	local ground, half, high = measure(troop, 2, 5)
	local main = color or Color3.fromRGB(64, 224, 255)
	local pieces: { Piece } = {}
	addRing(pieces, ground, half + 1.4, 12, main, 0, 0.45)
	for k = 0, 1 do
		table.insert(pieces, {
			part = takePart("Cylinder", if k == 0 then main else WHITE),
			delay = 0,
			life = 0.42,
			look = function(u)
				local width = (half * (if k == 0 then 2 else 1.1) + 0.6) * (1 - u ^ 2)
				local tall = (high + 7) * (0.5 + 0.5 * slowDown(u))
				return CFrame.new(ground + Vector3.new(0, tall / 2, 0)) * CFrame.Angles(0, 0, pi / 2),
					Vector3.new(tall, width, width),
					0.55 + 0.4 * u
			end,
		})
	end
	for k = 1, 10 do
		local angle, speed = k * 2 * pi / 10, chance(0.7, 1.2)
		table.insert(pieces, {
			part = takePart("Block", if k % 2 == 0 then WHITE else main),
			delay = 0.06 + chance(0, 0.12),
			life = chance(0.4, 0.6),
			look = function(u)
				return CFrame.new(
					ground
						+ Vector3.new(
							cos(angle) * (half + 0.5),
							0.3 + high * speed * slowDown(u),
							sin(angle) * (half + 0.5)
						)
				) * CFrame.Angles(0, pi / 4 + u * 4, 0),
					Vector3.new(0.24, 1.1, 0.24) * (1 - u),
					0
			end,
		})
	end
	burst(pieces)
end

--[[ a puff and a small ghost that floats up when a troop is defeated ]]
function CombatEffects.defeat(troop: Model | Vector3)
	local ground, half, high = measure(troop, 1.6, 5)
	local width = clamp(half * 0.75, 1.1, 2.6)
	local pieces: { Piece } = {}
	local GHOST, EYE = Color3.fromRGB(236, 244, 255), Color3.fromRGB(40, 34, 60)
	for k = 1, 9 do
		local angle, big = k * 2 * pi / 9, width * chance(0.65, 1)
		table.insert(pieces, {
			part = takePart("Block", if k % 2 == 0 then SMOKE_LIGHT else Color3.fromRGB(190, 190, 206), PLASTIC),
			delay = chance(0, 0.05),
			life = chance(0.4, 0.6),
			look = function(u)
				local out = width * (0.5 + 1.3 * slowDown(u))
				return CFrame.new(
					ground
						+ Vector3.new(cos(angle) * out, high * 0.3 + (k % 3) * high * 0.16 * (1 + u), sin(angle) * out)
				) * CFrame.Angles(k, k * 2 + u, u),
					Vector3.one * big * math.min(1, 0.4 + u * 5) * (1 - u ^ 2),
					0.1 + 0.4 * u
			end,
		})
	end
	local function ghost(u: number): CFrame
		return CFrame.new(ground + Vector3.new(sin(u * 9) * 0.35 * width, high * 0.35 + (high * 0.6 + 4) * u, 0))
			* CFrame.Angles(0, sin(u * 5) * 0.4, sin(u * 9 + 1) * 0.12)
	end
	local function clear(u: number): number
		return 0.12 + 0.88 * clamp((u - 0.55) / 0.45, 0, 1)
	end
	local body = {
		{ shape = "Ball", size = Vector3.one, at = Vector3.new(0, 0.42, 0) },
		{ shape = "Block", size = Vector3.new(0.9, 0.85, 0.9), at = Vector3.zero },
		{ shape = "Block", size = Vector3.new(0.26, 0.42, 0.7), at = Vector3.new(-0.3, -0.55, 0) },
		{ shape = "Block", size = Vector3.new(0.26, 0.42, 0.7), at = Vector3.new(0.3, -0.55, 0) },
		{ shape = "Block", size = Vector3.new(0.15, 0.25, 0.1), at = Vector3.new(-0.2, 0.4, -0.48) },
		{ shape = "Block", size = Vector3.new(0.15, 0.25, 0.1), at = Vector3.new(0.2, 0.4, -0.48) },
	}
	for k, b in body do
		table.insert(pieces, {
			part = takePart(b.shape, if k > 4 then EYE else GHOST, if k > 4 then PLASTIC else NEON),
			delay = 0.12,
			life = 1.25,
			look = function(u)
				local grow = width * math.min(1, u * 8)
				return ghost(u) * CFrame.new(b.at * grow), b.size * grow, clear(u)
			end,
		})
	end
	burst(pieces)
end

--[[ gold light when an upgrade is ready. Change the model about 0.6 seconds later, when the light covers it ]]
function CombatEffects.levelUp(building: Model | Vector3)
	local ground, half, high = measure(building, 6, 9)
	local GOLD, GOLD_LIGHT = Color3.fromRGB(255, 200, 60), Color3.fromRGB(255, 240, 170)
	local pieces: { Piece } = {}
	--[[ two rings climb up the building ]]
	for ring = 0, 1 do
		for k = 0, 15 do
			table.insert(pieces, {
				part = takePart("Block", if k % 2 == 0 then GOLD else GOLD_LIGHT),
				delay = ring * 0.28,
				life = 0.75,
				look = function(u)
					local r = half * (1.18 - 0.4 * u)
					return CFrame.new(ground + Vector3.new(0, 0.3 + high * 1.05 * slowDown(u), 0)) * CFrame.Angles(
						0,
						k * pi / 8 + u * 2.4 * (1 - 2 * ring),
						0
					) * CFrame.new(0, 0, -r),
						Vector3.new(2 * pi * r / 16 * 0.66, 0.42, 0.42),
						0.95 * u ^ 3
				end,
			})
		end
	end
	--[[ a column of light ]]
	for k = 0, 1 do
		table.insert(pieces, {
			part = takePart("Cylinder", if k == 0 then GOLD else WHITE),
			delay = 0.3,
			life = 0.75,
			look = function(u)
				local open = sin(pi * math.min(1, u * 1.05))
				local width = half * (if k == 0 then 1.9 else 1.45) * (0.35 + 0.65 * open)
				local tall = high * 1.5
				return CFrame.new(ground + Vector3.new(0, tall / 2, 0)) * CFrame.Angles(0, 0, pi / 2),
					Vector3.new(tall, width, width),
					1 - open * (if k == 0 then 0.55 else 0.75)
			end,
		})
	end
	--[[ stars: two crossed blocks each ]]
	for k = 1, 10 do
		local angle, up, size = k * 2.4, chance(0.5, 1.15), chance(0.8, 1.3)
		for part = 0, 1 do
			table.insert(pieces, {
				part = takePart("Block", if k % 2 == 0 then GOLD_LIGHT else GOLD),
				delay = 0.62 + k * 0.03,
				life = 0.95,
				look = function(u)
					local out = half * (0.5 + 0.85 * slowDown(u))
					return CFrame.new(
						ground + Vector3.new(cos(angle) * out, high * up * (0.6 + 0.6 * slowDown(u)), sin(angle) * out)
					) * CFrame.Angles(0, u * 5 + k, part * pi / 4),
						Vector3.new(size, size, size * 0.35) * math.min(1, u * 6) * (1 - u ^ 3),
						0
				end,
			})
		end
	end
	addRing(pieces, ground, half * 1.8, 16, GOLD_LIGHT, 0.6, 0.5)
	burst(pieces)
end

--[[ fireworks and confetti when the battle is won ]]
function CombatEffects.victory(position: Vector3)
	local pieces: { Piece } = {}
	local COLORS = {
		Color3.fromRGB(255, 200, 60),
		Color3.fromRGB(98, 78, 222),
		Color3.fromRGB(64, 224, 255),
		Color3.fromRGB(240, 110, 180),
		WHITE,
	}
	for k = 1, 44 do
		local angle, out, up = k * 2.4, chance(2, 9), chance(11, 17)
		local life, spin = chance(2.4, 3.2), chance(4, 9)
		table.insert(pieces, {
			part = takePart("Block", COLORS[k % #COLORS + 1], PLASTIC),
			delay = chance(0, 0.25),
			life = life,
			look = function(u)
				--[[ shoots up quickly, then flutters down ]]
				local rise = if u < 0.22 then slowDown(u / 0.22) else 1 - ((u - 0.22) / 0.78) ^ 1.25
				local far = out * slowDown(math.min(1, u * 2.2))
				local sway = sin(u * spin * 2 + k) * 0.7 * u
				return CFrame.new(position + Vector3.new(cos(angle) * far + sway, 0.2 + up * rise, sin(angle) * far))
					* CFrame.Angles(u * spin * 3 + k, k, u * spin * 2),
					Vector3.new(0.55, 0.08, 0.34),
					if u > 0.9 then (u - 0.9) * 10 else 0
			end,
		})
	end
	for show, spot in { Vector3.new(-6, 15, 0), Vector3.new(6, 17, 2), Vector3.new(0, 20, -1) } do
		local centre, color = position + spot, COLORS[show]
		local delay = 0.25 + show * 0.42
		for k = 1, 16 do
			local lift = 1 - 2 * (k - 0.5) / 16
			local flat, angle = math.sqrt(1 - lift * lift), k * 2.4
			local direction = Vector3.new(cos(angle) * flat, lift, sin(angle) * flat)
			local turn = CFrame.lookAt(centre, centre + direction)
			table.insert(pieces, {
				part = takePart("Block", if k % 4 == 0 then WHITE else color),
				delay = delay,
				life = 0.95,
				look = function(u)
					return turn * CFrame.new(0, 0, -0.4 - 4.6 * slowDown(u)) + Vector3.new(0, -1.8 * u * u, 0),
						Vector3.new(0.3 * (1 - u ^ 2), 0.3 * (1 - u ^ 2), 1.5 * (1 - u) + 0.2),
						0.9 * u ^ 3
				end,
			})
		end
	end
	burst(pieces)
end

--[[ ================ lightning ================ ]]

--[[ one bolt from the sky; also good for a tower that shoots lightning ]]
function CombatEffects.lightning(position: Vector3)
	local pieces: { Piece } = {}
	local HEIGHT, STEPS = 26, 7
	local points = {}
	for i = 0, STEPS do
		local s = i / STEPS
		local wide = if i == STEPS then 0 else 1.9 * (1 - s * 0.5)
		points[i] = position + Vector3.new(chance(-wide, wide), HEIGHT * (1 - s), chance(-wide, wide))
	end
	local function flicker(u: number): number
		if u < 0.35 then
			return 0
		elseif u < 0.48 then
			return 0.75
		end
		return clamp((u - 0.48) / 0.52, 0, 1) ^ 2
	end
	for i = 0, STEPS - 1 do
		local a, b = points[i], points[i + 1]
		local place = CFrame.lookAt((a + b) / 2, b, Vector3.xAxis) * CFrame.Angles(0, 0, pi / 4)
		local long = (b - a).Magnitude + 0.25
		for layer = 1, 2 do
			table.insert(pieces, {
				part = takePart("Block", if layer == 1 then WHITE else YELLOW),
				delay = i * 0.006,
				life = 0.34,
				look = function(u)
					local thick = (if layer == 1 then 0.34 else 0.85) * (1 - 0.6 * u)
					return place,
						Vector3.new(thick, thick, long),
						if layer == 1 then flicker(u) else 0.45 + 0.55 * flicker(u)
				end,
			})
		end
	end
	addFlash(pieces, position + Vector3.new(0, 0.6, 0), 4, CREAM, 0.26)
	addRing(pieces, position, 3, 10, YELLOW, 0.03, 0.32)
	addDebris(pieces, position, 7, 7, 0.32, { YELLOW, CREAM }, NEON, 0.5)
	addBurn(pieces, position, 2.4, 1.6)
	burst(pieces)
end

--[[ a burning rock that falls out of the sky and explodes ]]
function CombatEffects.meteor(position: Vector3, radius: number)
	CombatEffects.shootBall("Mortar", position + Vector3.new(-16, 44, -10), position, {
		time = 0.3,
		arc = 0,
		radius = radius,
	})
end

--[[ ================ area spells ================ ]]

local aurasOnMap = 0
type Aura = {
	unit: Model,
	parts: { BasePart },
	wide: number,
	high: number,
	feet: number,
	entered: number,
	left: number?,
	last: Vector3,
}

--[[ a spell bottle falls and breaks; the circle opens when it lands ]]
local function dropBottle(position: Vector3, look: Look)
	local pieces: { Piece } = {}
	local function fall(u: number): CFrame
		return CFrame.new(position + Vector3.new(0, 0.9 + 15 * (1 - u * u), 0)) * CFrame.Angles(u * 5, 0, u * 2)
	end
	local bottle = {
		{ shape = "Ball", wide = 1.7, high = 1.7, up = 0, color = look.main, material = NEON },
		{ shape = "Block", wide = 0.7, high = 0.8, up = 1.05, color = look.light, material = NEON },
		{ shape = "Block", wide = 0.5, high = 0.45, up = 1.6, color = Color3.fromRGB(122, 82, 54), material = PLASTIC },
	}
	for _, p in bottle do
		table.insert(pieces, {
			part = takePart(p.shape, p.color, p.material),
			delay = 0,
			life = BOTTLE_TIME,
			look = function(u)
				return fall(u) * CFrame.new(0, p.up, 0), Vector3.new(p.wide, p.high, p.wide), 0
			end,
		})
	end
	burst(pieces)
end

local function breakBottle(position: Vector3, look: Look)
	local pieces: { Piece } = {}
	addFlash(pieces, position + Vector3.new(0, 0.8, 0), 4, look.light, 0.25)
	addDebris(pieces, position, 9, 8, 0.4, { look.light, look.main, WHITE }, NEON, 0.5)
	burst(pieces)
end

--[[ a plus sign that looks right from every side: three bars ]]
local function putPlus(parts: { BasePart }, first: number, place: CFrame, size: number, clear: number)
	local thick = size * 0.32
	put(parts[first], place, Vector3.new(thick, size, thick), clear)
	put(parts[first + 1], place, Vector3.new(size, thick, thick), clear)
	put(parts[first + 2], place, Vector3.new(thick, thick, size), clear)
end

--[[ returns a function that ends the spell early ]]
function CombatEffects.castSpell(name: string, position: Vector3, options: SpellOptions?): () -> ()
	local o: SpellOptions = options or {}
	local look = LOOKS[name]
	assert(look, `There is no spell called {name}`)
	local radius = o.radius or 10
	local length = o.time or (if name == "Lightning" then 1.4 else 6)
	local heals, storms = name == "Healing", name == "Lightning"

	--[[ ring of dashes, a thin ring that keeps growing from the middle, and the things that rise ]]
	local DASHES, WAVE = 26, 18
	local RISING = if storms then 0 elseif heals then 7 else 18
	local parts: { BasePart } = {}
	local disc = takePart("Cylinder", look.main)
	table.insert(parts, disc)
	local dashes, wave, rising = {}, {}, {}
	for k = 1, DASHES do
		dashes[k] = takePart("Block", if k % 2 == 0 then look.main else look.light)
		table.insert(parts, dashes[k])
	end
	for k = 1, WAVE do
		wave[k] = takePart("Block", look.light)
		table.insert(parts, wave[k])
	end
	for k = 1, RISING * (if heals then 3 else 1) do
		rising[k] = takePart("Block", if heals then look.light elseif k % 3 == 0 then look.light else look.main)
		table.insert(parts, rising[k])
	end

	--[[ ---- units in the circle ---- ]]
	local auras: { [Instance]: Aura } = {}

	local function getUnits(): { Model }
		local found = {}
		if o.units then
			for _, unit in o.units() do
				if unit:IsA("Model") and unit.Parent then
					local offset = unit:GetPivot().Position - position
					if offset.X * offset.X + offset.Z * offset.Z <= radius * radius then
						table.insert(found, unit)
					end
				end
			end
		end
		return found
	end

	local function enter(unit: Model, now: number)
		local box, size = unit:GetBoundingBox()
		local pivot = unit:GetPivot().Position
		local auraParts = { takePart("Cylinder", if heals then look.light else look.main) }
		for k = 1, if heals then 6 else 7 do
			table.insert(auraParts, takePart("Block", if heals or k % 2 == 0 then look.light else look.main))
		end
		auras[unit] = {
			unit = unit,
			parts = auraParts,
			wide = clamp(math.min(size.X, size.Z), 2, 14) / 2 + 0.7,
			high = clamp(size.Y, 2, 14),
			feet = box.Position.Y - size.Y / 2 - pivot.Y,
			entered = now,
			last = pivot,
		}
		aurasOnMap += 1
		if o.onEnter then
			task.spawn(o.onEnter, unit)
		end
	end

	local function leave(aura: Aura, now: number)
		aura.left = now
		if o.onLeave then
			task.spawn(o.onLeave, aura.unit)
		end
	end

	local function checkUnits(now: number, open: boolean)
		local inside: { [Instance]: boolean } = {}
		if open then
			for _, unit in getUnits() do
				inside[unit] = true
				local aura = auras[unit]
				if aura and aura.left then
					--[[ it came back before its light was gone ]]
					aura.left = nil
					if o.onEnter then
						task.spawn(o.onEnter, unit)
					end
				elseif not aura and aurasOnMap < MAX_AURAS then
					enter(unit, now)
				end
			end
		end
		for unit, aura in auras do
			if not inside[unit] and not aura.left then
				leave(aura, now)
			end
		end
	end

	local function drawAura(aura: Aura, now: number): boolean
		local strength = clamp((now - aura.entered) / 0.2, 0, 1)
		if aura.left then
			strength *= 1 - clamp((now - aura.left) / 0.25, 0, 1)
			if strength <= 0 then
				return false
			end
		end
		if aura.unit.Parent then
			aura.last = aura.unit:GetPivot().Position
		end
		local feet = CFrame.new(aura.last + Vector3.new(0, aura.feet, 0))
		local t = now - aura.entered
		local pulse = if heals then 0.5 + 0.5 * sin(t * 4) else 0.5 + 0.5 * sin(t * 11)
		local width = 2 * aura.wide * (0.92 + 0.1 * pulse) * strength
		put(
			aura.parts[1],
			feet * CFrame.new(0, 0.14, 0) * CFrame.Angles(0, 0, pi / 2),
			Vector3.new(0.08, width, width),
			1 - strength * (0.42 + 0.2 * pulse)
		)
		if heals then
			--[[ two plus signs float up around the unit ]]
			for k = 0, 1 do
				local u = (t * 0.75 + k * 0.5) % 1
				local angle = k * pi + math.floor(t * 0.75 + k * 0.5) * 2.4
				local place = feet
					* CFrame.Angles(0, angle, 0)
					* CFrame.new(0, 0.6 + aura.high * 0.95 * u, -aura.wide * 0.95)
					* CFrame.Angles(0, t * 2, 0)
				putPlus(
					aura.parts,
					2 + k * 3,
					place,
					1.15 * strength * math.min(1, u * 6) * math.min(1, (1 - u) * 4),
					0
				)
			end
		else
			--[[ sharp lights race around the unit and up ]]
			for k = 0, 6 do
				local u = (t * 1.5 + k / 7) % 1
				local angle = k * 2 * pi / 7 + t * 3.4
				local grow = strength * math.min(1, u * 5) * (1 - u ^ 3)
				local place = feet
					* CFrame.Angles(0, angle, 0)
					* CFrame.new(0, 0.4 + aura.high * 0.9 * u, -aura.wide)
					* CFrame.Angles(0, pi / 4, 0)
				put(aura.parts[2 + k], place, Vector3.new(0.26 * grow, 1.7 * grow, 0.26 * grow), 0.05)
			end
		end
		return true
	end

	--[[ ---- the circle ---- ]]
	local started = os.clock() - (if o.noBottle then BOTTLE_TIME else 0)
	local centre = CFrame.new(position)
	local broken = false
	local nextCheck, nextStrike, struck = 0, 0, 0
	local strikes = o.strikes or 5

	if not o.noBottle then
		dropBottle(position, look)
	end

	run(function(now)
		local t = now - started - BOTTLE_TIME
		if t < 0 then
			return true
		end
		if not broken then
			broken = true
			breakBottle(position, look)
		end
		local ending = clamp((t - length) / 0.4, 0, 1)
		local open = t < length

		if not storms and now >= nextCheck then
			nextCheck = now + CHECK_TIME
			checkUnits(now, open)
		end
		for unit, aura in auras do
			if not drawAura(aura, now) then
				giveParts(aura.parts)
				auras[unit] = nil
				aurasOnMap -= 1
			end
		end

		--[[ lightning: each bolt takes a unit in range; with none left it hits a free spot ]]
		if storms and open and struck < strikes and t >= nextStrike then
			struck += 1
			nextStrike = struck * (length - 0.3) / strikes
			local inRange = getUnits()
			local unit = if #inRange > 0 then inRange[(struck - 1) % #inRange + 1] else nil
			local angle, far = chance(0, 2 * pi), radius * 0.8 * math.sqrt(math.random())
			local spot = position + Vector3.new(cos(angle) * far, 0, sin(angle) * far)
			if unit and struck <= #inRange * 2 then
				local at = unit:GetPivot().Position
				spot = Vector3.new(at.X, position.Y, at.Z)
			else
				unit = nil
			end
			CombatEffects.lightning(spot)
			if o.onStrike then
				task.spawn(o.onStrike, spot, unit)
			end
		end

		if ending >= 1 then
			return next(auras) ~= nil
		end
		local r = radius * slowDown(clamp(t / 0.35, 0, 1))
		local beat = if heals then 0.5 + 0.5 * sin(t * 3) else 0.5 + 0.5 * sin(t * 9)
		put(
			disc,
			centre * CFrame.new(0, 0.06, 0) * CFrame.Angles(0, 0, pi / 2),
			Vector3.new(0.06, 2 * r, 2 * r),
			1 - (1 - ending) * ((if name == "Rage" then 0.56 else 0.2) + 0.08 * beat)
		)

		local spin = if heals then 0.35 else 0.9
		local dash = 2 * pi * r / DASHES * 0.66
		for k = 1, DASHES do
			local place = centre * CFrame.Angles(0, k * 2 * pi / DASHES + t * spin, 0) * CFrame.new(0, 0.28, -r)
			local high = if heals then 0.3 else 0.3 + 0.5 * beat * (k % 2)
			put(
				dashes[k],
				place * CFrame.new(0, high / 2 - 0.15, 0),
				Vector3.new(dash, high, 0.34),
				0.05 + 0.95 * ending
			)
		end

		local w = (t * (if heals then 0.6 else 1.25)) % 1
		for k = 1, WAVE do
			local place = centre * CFrame.Angles(0, k * 2 * pi / WAVE, 0) * CFrame.new(0, 0.2, -r * w)
			put(
				wave[k],
				place,
				Vector3.new(2 * r * w * math.tan(pi / WAVE) + 0.05, 0.1, 0.2),
				1 - (1 - ending) * 0.7 * (1 - w) * math.min(1, w * 6)
			)
		end

		for k = 1, RISING do
			local speed = if heals then 0.45 else 0.95
			local turn = t * speed + k / RISING
			local u, round = turn % 1, math.floor(turn)
			local angle, far = mixed(k, round) * 2 * pi, r * 0.92 * math.sqrt(mixed(round, k + 5))
			local fade = (1 - ending) * math.min(1, u * 5) * math.min(1, (1 - u) * 3)
			local place = centre * CFrame.new(cos(angle) * far, 0.5 + (if heals then 5 else 6) * u, sin(angle) * far)
			if heals then
				putPlus(rising, k * 3 - 2, place * CFrame.Angles(0, t * 1.5 + k, 0), 1.3 * fade, 0.05)
			else
				put(
					rising[k],
					place * CFrame.Angles(0, pi / 4, 0),
					Vector3.new(0.3 * fade, 1.5 * fade, 0.3 * fade),
					0.1
				)
			end
		end
		return true
	end, function()
		giveParts(parts)
		for _, aura in auras do
			giveParts(aura.parts)
			aurasOnMap -= 1
		end
	end)

	return function()
		length = math.min(length, os.clock() - started - BOTTLE_TIME)
	end
end

--[[ ================ arrow ================ ]]

--[[ level is the name of a model in the Arrow folder: 1 is wood, 2 bronze, 3 silver, 4 gold with a crystal tip ]]
function CombatEffects.shootArrow(level: number, from: Vector3, target: Target, options: ArrowOptions?)
	local o: ArrowOptions = options or {}
	local template = findTemplate("Arrow", tostring(level))
	if not template then
		return
	end
	local model = takeModel(template)
	local root = model.PrimaryPart :: BasePart
	local trail = root:FindFirstChildOfClass("Trail") :: Trail
	local offset = o.offset or Vector3.zero

	--[[ a moving troop is followed; if it dies on the way, the arrow flies to where it was ]]
	local goal = Vector3.zero
	local function findGoal(): Vector3
		if typeof(target) == "Vector3" then
			goal = target + offset
		elseif target.Parent then
			goal = target:GetPivot().Position + offset
		end
		return goal
	end
	findGoal()

	local distance = (goal - from).Magnitude
	local flight = math.max(o.time or distance / (o.speed or ARROW_SPEED), 0.05)
	local arc = o.arc or distance * 0.12
	local started = os.clock()
	local stuck: CFrame? = nil -- where the arrow sits, seen from the target

	local function place(s: number): CFrame
		local line = findGoal() - from
		local position = from + line * s + Vector3.new(0, 4 * arc * s * (1 - s), 0)
		local direction = line + Vector3.new(0, 4 * arc * (1 - 2 * s), 0)
		if math.abs(direction.X) + math.abs(direction.Z) < 0.01 then
			direction -= Vector3.zAxis * 0.01 -- straight up or down: give it a side to look at
		end
		return CFrame.lookAt(position, position + direction) * CFrame.new(0, 0, ARROW_HALF)
	end

	root.CFrame = place(0)
	trail:Clear()
	trail.Enabled = true

	run(function(now)
		local s = (now - started) / flight
		if s < 1 then
			move(root, place(s))
			return true
		end
		if not stuck then
			local last = place(1)
			trail.Enabled = false
			stuck = if typeof(target) == "Vector3" then last else target:GetPivot():ToObjectSpace(last)
			if o.onHit then
				task.spawn(o.onHit)
			end
		end
		if now - started > flight + STICK_TIME then
			return false
		end
		if typeof(target) == "Vector3" then
			move(root, stuck :: CFrame)
			return true
		elseif target.Parent then
			move(root, target:GetPivot() * (stuck :: CFrame))
			return true
		end
		return false
	end, function()
		trail.Enabled = false -- it may still be flying, and the pool is far away
		giveModel(template, model)
	end)
end

--[[ ================ sword slash ================ ]]

--[[ centre is the middle of the swing, usually the attacker's chest, and looks where the attacker looks ]]
function CombatEffects.slash(centre: CFrame, options: SlashOptions?)
	local o: SlashOptions = options or {}
	local template = findTemplate("SwordSlash")
	if not template then
		return
	end
	local model = takeModel(template)
	local root = model.PrimaryPart :: BasePart
	model:ScaleTo(o.size or 1)

	local parts: { { part: BasePart, order: number, clear: number } } = {}
	for _, item in model:GetChildren() do
		local order = item:GetAttribute("Order")
		if item:IsA("BasePart") and order then
			if item.Name == "Blade" then
				item.Color = o.color or (template:FindFirstChild("Blade") :: BasePart).Color
			end
			item.Transparency = 1
			table.insert(parts, {
				part = item :: BasePart,
				order = order :: number,
				clear = (item:GetAttribute("Clear") or 0) :: number,
			})
		end
	end

	local start = centre * CFrame.Angles(0, 0, math.rad(o.tilt or 0))
	local length = o.time or SLASH_TIME
	local started = os.clock()
	root.CFrame = start

	run(function(now)
		local u = (now - started) / length
		if u >= 1 then
			return false
		end
		for _, p in parts do
			--[[ the light runs along the blade in the first 40% of the time, then each part fades ]]
			local age = u - p.order * 0.4
			local fade = clamp(age / 0.6, 0, 1)
			p.part.Transparency = if age < 0 then 1 else p.clear + (1 - p.clear) * fade * fade
		end
		move(root, start * CFrame.Angles(0, math.rad(14 * u), 0) * CFrame.new(0, 0, -0.5 * u))
		return true
	end, function()
		for _, p in parts do
			p.part.Transparency = 1
		end
		giveModel(template, model)
	end)
end

return CombatEffects
