--!strict
--!native

export type GridPosition = {
	GridX: number,
	GridZ: number,
}

export type FlowField = {
	[number]: number,
}

--ขอบสนาม
export type Bounds = {
	MinX: number,
	MaxX: number,
	MinZ: number,
	MaxZ: number,
}

--ช่องที่มีของขวาง (ตึก กำแพง ต้นไม้): ต้องพังก่อนถึงจะเดินผ่านได้
export type Occupied = {
	[number]: any,
}

local Pathfinding = {}

-- ใช้สร้าง field (BFS 4 ทิศ → เลขคือจำนวนก้าวแนวตรง, ห้ามใส่ทแยงไม่งั้นน้ำทะลุมุมกำแพง)
local NEIGHBORS = {
	{ GridX = 0, GridZ = -1 }, -- Up
	{ GridX = 0, GridZ = 1 }, -- Down
	{ GridX = -1, GridZ = 0 }, -- Left
	{ GridX = 1, GridZ = 0 }, -- Right
}

-- ใช้ตอนเดิน (8 ทิศ) ลำดับคือ tie-breaker ห้ามสลับ → deterministic
local MOVE_NEIGHBORS = {
	{ GridX = 0, GridZ = -1 }, -- Up
	{ GridX = 0, GridZ = 1 }, -- Down
	{ GridX = -1, GridZ = 0 }, -- Left
	{ GridX = 1, GridZ = 0 }, -- Right
	{ GridX = -1, GridZ = -1 }, -- UpLeft
	{ GridX = 1, GridZ = -1 }, -- UpRight
	{ GridX = -1, GridZ = 1 }, -- DownLeft
	{ GridX = 1, GridZ = 1 }, -- DownRight
}

local STRIDE = 100 -- ponytail: bounds เป็น 0-based (พิกัด 0..99/แกน) เลยไม่ต้อง offset; ถ้าวันไหน Min ติดลบ ใช้ (x-MinX)

function Pathfinding.key(gridX: number, gridZ: number): number
	return gridX * STRIDE + gridZ
end

function Pathfinding.decode(hash: number): (number, number)
	return math.floor(hash / STRIDE), hash % STRIDE
end

local function key(position: GridPosition): number
	return Pathfinding.key(position.GridX, position.GridZ)
end

-- สร้างสนามจากเป้าหมาย: ค่าของช่อง = จำนวนก้าวที่ใช้จากช่องนั้นไปถึงเป้า
-- ช่องที่มีของขวางนับเพิ่มอีก breakSteps ก้าว: ยอมอ้อมได้ไม่เกินนั้น ไกลกว่านี้พังทิ้งเร็วกว่า
-- ทุกช่องจึงมีทางไปถึงเป้าเสมอ ทหารไม่มีวันติดอยู่กับที่
-- ค่าที่เพิ่มขึ้นกับช่องปลายทางอย่างเดียว คนแรกที่มาถึงช่องนั้นจึงเป็นทางที่สั้นที่สุดเสมอ
function Pathfinding.buildFlowField(
	goals: { GridPosition },
	bounds: Bounds,
	occupied: Occupied,
	breakSteps: number
): FlowField
	-- ทำงานหลายพันช่องต่อครั้ง และสร้างใหม่ทุกครั้งที่ตึกพัง: จองขนาดไว้ก่อน, คิวเก็บ key แทน table,
	-- คิด key ตรงนี้แทนการเรียก Pathfinding.key → เร็วขึ้นราว 2.5 เท่า
	local minX, maxX, minZ, maxZ = bounds.MinX, bounds.MaxX, bounds.MinZ, bounds.MaxZ
	local flow: FlowField = table.create((maxX + 1) * STRIDE) :: any

	-- ช่องที่รอขยาย แยกตามระยะ: ระยะใกล้ทำก่อนเสมอ
	local rings: { [number]: { number } } = { [0] = {} }
	for _, goal in goals do
		local goalKey = key(goal)
		flow[goalKey] = 0 -- 0 = target
		table.insert(rings[0], goalKey)
	end

	local waiting = #goals
	local dist = 0
	while waiting > 0 do
		local ring = rings[dist]
		if ring then
			waiting -= #ring
			for _, cur in ring do
				local curX, curZ = cur // STRIDE, cur % STRIDE
				for _, dir in NEIGHBORS do
					local Gx = curX + dir.GridX
					local Gz = curZ + dir.GridZ
					local Nkey = Gx * STRIDE + Gz
					if Gx >= minX and Gx <= maxX and Gz >= minZ and Gz <= maxZ and flow[Nkey] == nil then
						local nextDist = if occupied[Nkey] then dist + 1 + breakSteps else dist + 1
						flow[Nkey] = nextDist
						waiting += 1
						local nextRing = rings[nextDist]
						if nextRing then
							table.insert(nextRing, Nkey)
						else
							rings[nextDist] = { Nkey }
						end
					end
				end
			end
			rings[dist] = nil :: any
		end
		dist += 1
	end

	return flow
end

-- ดึงตำแหน่งปัจจุบันของตัวเอง และสนามระยะทางของเป้าหมาย คืนค่าตำแหน่งที่ตัวเองต้องเดินถัดไป
-- (ไหลลงเขา: ก้าวไปเพื่อนบ้าน 8 ทิศที่เลขต่ำกว่าตัวเองและต่ำที่สุด)
-- ช่องที่คืนอาจมีของขวาง: ผู้เรียกต้องพังก่อนเดิน
function Pathfinding.nextStep(flow: FlowField, currentPosition: GridPosition, occupied: Occupied): GridPosition?
	local currentDist = flow[key(currentPosition)]
	-- อยู่นอกสนาม
	if currentDist == nil then
		return nil
	end

	-- ยืนบนเป้าหมายแล้ว ไม่ต้องเดินต่อ
	if currentDist == 0 then
		return nil
	end

	local bestDist = currentDist
	local bestPosition: GridPosition? = nil

	for _, step in MOVE_NEIGHBORS do
		local Gx = currentPosition.GridX + step.GridX
		local Gz = currentPosition.GridZ + step.GridZ
		local nextValue = flow[Pathfinding.key(Gx, Gz)]
		if nextValue == nil then
			continue
		end

		-- กัน corner-cutting: ก้าวทแยงได้ต่อเมื่อปลายทางและช่องแนวตรงข้างตัวทั้งคู่ว่าง
		if
			step.GridX ~= 0
			and step.GridZ ~= 0
			and (
				occupied[Pathfinding.key(Gx, Gz)]
				or occupied[Pathfinding.key(Gx, currentPosition.GridZ)]
				or occupied[Pathfinding.key(currentPosition.GridX, Gz)]
			)
		then
			continue
		end

		-- strict < : เจอเลขเท่ากันตัวแรกในลำดับชนะ → deterministic
		if nextValue < bestDist then
			bestDist = nextValue
			bestPosition = { GridX = Gx, GridZ = Gz }
		end
	end

	return bestPosition
end

return Pathfinding
