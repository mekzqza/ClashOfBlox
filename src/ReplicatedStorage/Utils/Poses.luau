--!strict
--[[
    ท่าทางจากคลิป (KeyframeSequence ใน Assets.UnitsAnimations) ให้ผู้เรียกเอาไปขยับข้อต่อเอง
    Animator เล่นได้แต่แอนิเมชันที่อัปโหลดแล้ว; แบบนี้แก้คลิปใน Studio แล้วเห็นผลเลย ไม่ต้องอัปโหลดอะไร
]]
type Key = { Time: number, CFrame: CFrame, IsSteady: boolean }
export type Clip = {
	Length: number, -- วินาที
	IsLoop: boolean,
	Tracks: { [string]: { Key } }, -- key = ชื่อ Part1 ของข้อต่อ
}

local Poses = {}

function Poses.read(sequence: KeyframeSequence): Clip
	local frames: { Keyframe } = {}
	for _, child in sequence:GetChildren() do
		if child:IsA("Keyframe") then
			table.insert(frames, child)
		end
	end
	table.sort(frames, function(a, b)
		return a.Time < b.Time
	end)

	local clip: Clip = { Length = 0, IsLoop = sequence.Loop, Tracks = {} }
	for _, frame in frames do
		clip.Length = frame.Time
		for _, pose in frame:GetDescendants() do
			if pose:IsA("Pose") and pose.Weight > 0 then -- 0 = มีไว้เป็นกิ่งของชิ้นอื่นเฉยๆ
				local track = clip.Tracks[pose.Name] or {}
				clip.Tracks[pose.Name] = track
				table.insert(track, {
					Time = frame.Time,
					CFrame = pose.CFrame,
					IsSteady = pose.EasingStyle == Enum.PoseEasingStyle.Linear,
				})
			end
		end
	end
	return clip
end

-- ท่าของชิ้นส่วนนี้ ณ วินาทีที่ at; เลยตอนจบ = วนใหม่ หรือค้างท่าสุดท้าย; ไม่มีในคลิป = ท่ายืนตรง
function Poses.sample(clip: Clip, partName: string, at: number): CFrame
	local track = clip.Tracks[partName]
	if not track then
		return CFrame.identity
	end
	if clip.IsLoop and clip.Length > 0 then
		at %= clip.Length
	end
	local before = track[1]
	for _, key in track do
		if key.Time > at and key ~= before then
			local alpha = math.max(at - before.Time, 0) / (key.Time - before.Time)
			if not before.IsSteady then
				alpha = alpha * alpha * (3 - 2 * alpha) -- ออกตัวและหยุดนุ่มๆ
			end
			return before.CFrame:Lerp(key.CFrame, alpha)
		end
		before = key
	end
	return before.CFrame
end

return Poses
