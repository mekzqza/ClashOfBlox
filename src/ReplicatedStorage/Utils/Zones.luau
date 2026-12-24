--!strict
-- วาดกลุ่มช่องบนพื้นฐาน (ฝั่ง client เท่านั้น): เส้นรอบเขต และตารางหมากรุกข้างในถ้าขอ
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Pathfinding = require(ReplicatedStorage.Shared.Pathfinding)
local Simulation = require(ReplicatedStorage.Shared.Simulation)
local Effects = require(ReplicatedStorage.Utils.Effects)
local Ui = require(ReplicatedStorage.Utils.Ui)

local CONFIG = {
	CELL_SIZE = 4, --stud
	HEIGHT = 0.42, --stud เหนือ LogicPart; พื้นหญ้าที่ตาเห็นสูงกว่ามัน 0.32 ต่ำกว่านั้นจมหาย
	THICKNESS = 0.1, --stud
	GRID_TEXTURE = "rbxassetid://6372755229", -- ลายเดียวกับพื้นฐาน หนึ่งแผ่น = 2x2 ช่อง
}
local BOUNDS = Simulation.BOUNDS

export type Look = {
	Color: Color3,
	LineWidth: number, --stud
	HasGrid: boolean?,
}

type Piece = { X: number, Z: number, SizeX: number, SizeZ: number } -- หน่วยเป็นช่อง; เส้น = ด้านหนึ่งยาว 0

local Zones = {}

local function createPiece(folder: Instance, grid: any, look: Look, piece: Piece): BasePart
	local isLine = piece.SizeX == 0 or piece.SizeZ == 0
	local width = if isLine then look.LineWidth else 0
	local center: Vector3 = grid:GridCoordsToWorld(piece.X, piece.Z, piece.SizeX, piece.SizeZ)
	local part = Effects.part(folder, {
		Color = look.Color,
		Material = Enum.Material.SmoothPlastic,
		Transparency = if isLine then 0.3 else 1,
		Position = center + Vector3.new(0, CONFIG.HEIGHT, 0),
		Size = Vector3.new(
			piece.SizeX * CONFIG.CELL_SIZE + width,
			CONFIG.THICKNESS,
			piece.SizeZ * CONFIG.CELL_SIZE + width
		),
	})
	if not isLine then
		-- ลายเริ่มที่มุมไกลของแต่ละแผ่น: เลื่อนทีละช่องให้ต่อกันสนิททุกแผ่น
		local isOdd = (piece.X + piece.SizeX + piece.Z + piece.SizeZ) % 2 == 1
		Ui.new("Texture", part, {
			Texture = CONFIG.GRID_TEXTURE,
			Face = Enum.NormalId.Top,
			StudsPerTileU = CONFIG.CELL_SIZE * 2,
			StudsPerTileV = CONFIG.CELL_SIZE * 2,
			OffsetStudsU = if isOdd then CONFIG.CELL_SIZE else 0,
			Color3 = look.Color,
			Transparency = 0.35,
		})
	end
	return part
end

-- ทำให้ใน folder มีเขตนี้พอดี เรียกซ้ำเมื่อเขตเปลี่ยนได้: ชิ้นที่ยังอยู่ที่เดิมไม่ถูกสร้างใหม่
-- cells = เซตที่ key มาจาก Pathfinding.key (เช่น State.NoDrop), grid = สิ่งที่มี GridCoordsToWorld
function Zones.draw(folder: Instance, grid: any, cells: { [number]: any }, look: Look)
	local function isInside(x: number, z: number): boolean
		return x >= BOUNDS.MinX
			and x <= BOUNDS.MaxX
			and z >= BOUNDS.MinZ
			and z <= BOUNDS.MaxZ
			and cells[Pathfinding.key(x, z)] ~= nil
	end
	local wanted: { [string]: Piece } = {}
	-- ช่องหรือขอบที่ติดกันรวมเป็นชิ้นเดียว
	local function sweep(isAlongX: boolean, thickness: number, has: (x: number, z: number) -> boolean)
		for across = BOUNDS.MinX, BOUNDS.MaxX + 1 do
			local from: number? = nil
			for along = BOUNDS.MinX, BOUNDS.MaxX + 1 do
				if if isAlongX then has(along, across) else has(across, along) then
					from = from or along
				elseif from then
					local piece: Piece = if isAlongX
						then { X = from, Z = across, SizeX = along - from, SizeZ = thickness }
						else { X = across, Z = from, SizeX = thickness, SizeZ = along - from }
					wanted[`{piece.X},{piece.Z},{piece.SizeX},{piece.SizeZ}`] = piece
					from = nil
				end
			end
		end
	end
	sweep(true, 0, function(x, z)
		return isInside(x, z) ~= isInside(x, z - 1)
	end)
	sweep(false, 0, function(x, z)
		return isInside(x, z) ~= isInside(x - 1, z)
	end)
	if look.HasGrid then
		sweep(true, 1, isInside)
	end

	for _, old in folder:GetChildren() do
		if wanted[old.Name] then
			wanted[old.Name] = nil
		else
			old:Destroy()
		end
	end
	for name, piece in wanted do
		createPiece(folder, grid, look, piece).Name = name
	end
end

return Zones
