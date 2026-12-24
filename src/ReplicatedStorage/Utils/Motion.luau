--!strict
-- ชิ้นส่วนของตึกที่ขยับได้: คริสตัลลอย ธงพลิ้ว เปลวไฟ ป้อมที่หันหาเป้า (client เท่านั้น มีไว้ดูอย่างเดียว)
-- โมเดลใน Studio บอกเองว่าอะไรขยับ ผ่าน attribute ของ Motor6D ในตัวตึก เพิ่มของใหม่ได้โดยไม่ต้องแก้โค้ด:
--   Spin              หมุนรอบแกน Y ของข้อต่อ (เรเดียนต่อวินาที)
--   Bob, Turn, Sway   ขึ้นลง (stud), หันซ้ายขวา, แกว่งรอบแกน Z (เรเดียน) เป็นคลื่นความเร็ว Speed เริ่มที่ Phase
--   Kick              ถอยไปทาง +Z กี่ stud ตอนยิง
--   Muzzle (Vector3)  ปากกระบอกเทียบกับข้อต่อ กระสุนออกจากตรงนี้
-- ข้อต่อชื่อ Aim หันแกน -Z ไปหาเป้า
local RunService = game:GetService("RunService")

local Motion = {}

local AIM_RATE = 10 -- ยิ่งมากยิ่งหันถึงเป้าเร็ว
local KICK_TIME = 0.35 -- วินาทีที่ลำกล้องใช้เลื่อนกลับที่เดิม

type Joint = {
	Motor: Motor6D,
	Spin: number,
	Bob: number,
	Turn: number,
	Sway: number,
	Speed: number,
	Phase: number,
	Kick: number,
	Yaw: number?, -- เป้าอยู่ทางไหน; nil = ยังไม่เคยมีเป้า
	Angle: number, -- ตอนนี้หันไปทางไหน
	FiredAt: number,
}
type Body = {
	Joints: { Joint },
	Aim: Joint?,
	Gun: Joint?, -- ข้อต่อที่มี Muzzle
}
local bodies: { [Model]: Body } = {}
local isRunning = false

local function move(joint: Joint, now: number, delta: number)
	local wave = math.sin(now * joint.Speed + joint.Phase)
	if joint.Yaw then
		-- หันทางที่ใกล้กว่าเสมอ
		local turn = (joint.Yaw - joint.Angle + math.pi) % (2 * math.pi) - math.pi
		joint.Angle += turn * math.min(1, delta * AIM_RATE)
	else
		joint.Angle = now * joint.Spin + joint.Turn * wave
	end
	local kick = joint.Kick * math.max(0, 1 - (now - joint.FiredAt) / KICK_TIME) ^ 2
	joint.Motor.Transform = CFrame.new(0, joint.Bob * wave, 0)
		* CFrame.Angles(0, joint.Angle, joint.Sway * wave)
		* CFrame.new(0, 0, kick)
end

local function step(delta: number)
	local now = os.clock()
	for model, body in bodies do
		if not body.Joints[1].Motor.Parent then -- ตึกถูกลบไปแล้ว (ตึกที่แค่ซ่อนอยู่ตอน raid ยังมี Parent)
			bodies[model] = nil
			continue
		end
		for _, joint in body.Joints do
			move(joint, now, delta)
		end
	end
end

-- model ต้องเป็นตัวเดียวกับที่จะส่งให้ aim และ fire; หยุดขยับเองเมื่อตึกถูกลบ
function Motion.add(model: Model)
	local body: Body = { Joints = {}, Aim = nil, Gun = nil }
	for _, motor in model:GetDescendants() do
		if not motor:IsA("Motor6D") then
			continue
		end
		local function read(name: string): number
			return (motor:GetAttribute(name) :: number?) or 0
		end
		local joint: Joint = {
			Motor = motor,
			Spin = read("Spin"),
			Bob = read("Bob"),
			Turn = read("Turn"),
			Sway = read("Sway"),
			Speed = read("Speed"),
			Phase = read("Phase"),
			Kick = read("Kick"),
			Yaw = nil,
			Angle = 0,
			FiredAt = -math.huge,
		}
		table.insert(body.Joints, joint)
		if motor.Name == "Aim" then
			body.Aim = joint
		end
		if motor:GetAttribute("Muzzle") then
			body.Gun = joint
		end
	end
	if #body.Joints == 0 then
		return
	end
	bodies[model] = body
	if not isRunning then
		isRunning = true
		RunService.PreSimulation:Connect(step)
	end
end

function Motion.aim(model: Model, target: Vector3)
	local joint = if bodies[model] then bodies[model].Aim else nil
	if joint then
		local motor: any = joint.Motor
		local to = (motor.Part0.CFrame * motor.C0):PointToObjectSpace(target)
		joint.Yaw = math.atan2(-to.X, -to.Z)
	end
end

-- ยิง 1 นัด; คืนปากกระบอก (nil = โมเดลนี้ไม่ได้บอกไว้ว่าอยู่ตรงไหน)
function Motion.fire(model: Model, target: Vector3): Vector3?
	Motion.aim(model, target)
	local body = bodies[model]
	if not body or not body.Aim or not body.Gun then
		return nil
	end
	local aim, gun = body.Aim, body.Gun
	aim.Angle = aim.Yaw :: number -- นัดแรกยิงทันทีที่เห็นเป้า ไม่มีเวลาให้ค่อยๆ หัน
	gun.FiredAt = os.clock()

	-- คิดจากข้อต่อ ไม่อ่านจาก part: part ยังอยู่ท่าเดิมจนถึงเฟรมหน้า
	local deck: any, barrel: any = aim.Motor, gun.Motor
	local at = deck.Part0.CFrame * deck.C0 * CFrame.Angles(0, aim.Angle, 0)
	if gun ~= aim then
		at *= deck.C1:Inverse() * barrel.C0
	end
	return at:PointToWorldSpace(barrel:GetAttribute("Muzzle"))
end

return Motion
