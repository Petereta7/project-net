--!strict
-- RunSmearView (T-168.3): one character's run smear strokes (shared/RunSmear) drawn as white Beams. Everything is
-- built once in RunSmearView.new (RunSmear.maxStrokes Beams, two Attachments each, under Workspace.Terrain so an
-- Attachment's CFrame is its world CFrame); a frame only moves Attachments, sets curve / width and Enabled. No
-- Instance is created or destroyed per frame. Client only, cosmetic; nothing replicates (made on the client).

local Workspace = game:GetService("Workspace")

local RunSmear = require(game:GetService("ReplicatedStorage").Shared.RunSmear)

local RunSmearView = {}

type Slot = { beam: Beam, a0: Attachment, a1: Attachment }
export type View = {
	slots: { Slot },
	folder: Folder,
	hipLeft: Attachment,
	hipRight: Attachment,
	footLeft: BasePart,
	footRight: BasePart,
	root: BasePart,
	shown: number, -- slots enabled last frame
}

-- Brush look: solid white, unlit, fading from the head (Attachment0) to nothing at the tail.
local FADE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.6, 0.25),
	NumberSequenceKeypoint.new(1, 1),
})

local function attachmentOf(character: Model, part: string, name: string): Attachment?
	local p = character:FindFirstChild(part)
	local a = p and p:FindFirstChild(name)
	return if a and a:IsA("Attachment") then a else nil
end

local function partOf(character: Model, name: string): BasePart?
	local p = character:FindFirstChild(name)
	return if p and p:IsA("BasePart") then p else nil
end

-- The view for an R15 character, or nil when the rig lacks its hip attachments / feet / root.
function RunSmearView.new(character: Model, root: BasePart): View?
	local hipLeft = attachmentOf(character, "LeftUpperLeg", "LeftHipRigAttachment")
	local hipRight = attachmentOf(character, "RightUpperLeg", "RightHipRigAttachment")
	local footLeft, footRight = partOf(character, "LeftFoot"), partOf(character, "RightFoot")
	if not (hipLeft and hipRight and footLeft and footRight) then
		return nil
	end
	local folder = Instance.new("Folder")
	folder.Name = "RunSmear_" .. character.Name
	local slots: { Slot } = {}
	for i = 1, RunSmear.maxStrokes(RunSmear.params()) do
		local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
		a0.Name, a1.Name = `Smear{i}A`, `Smear{i}B`
		local beam = Instance.new("Beam")
		beam.Name = `Smear{i}`
		beam.Enabled = false
		beam.Attachment0, beam.Attachment1 = a0, a1
		beam.Color = ColorSequence.new(Color3.new(1, 1, 1))
		beam.Transparency = FADE
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.FaceCamera = true
		beam.Segments = 12
		a0.Parent, a1.Parent = Workspace.Terrain, Workspace.Terrain
		beam.Parent = folder
		table.insert(slots, { beam = beam, a0 = a0, a1 = a1 })
	end
	folder.Parent = Workspace.Terrain
	return {
		slots = slots,
		folder = folder,
		hipLeft = hipLeft,
		hipRight = hipRight,
		footLeft = footLeft,
		footRight = footRight,
		root = root,
		shown = 0,
	}
end

-- Draws `kind` (RunSmear.frame) on the rig as it stands now (call after the simulation step: PreRender).
function RunSmearView.draw(view: View, kind: RunSmear.Kind, side: RunSmear.Side?, p: RunSmear.Params)
	local strokes: { RunSmear.Stroke } = {}
	if kind ~= "none" then
		local cf = view.root.CFrame
		strokes = RunSmear.strokes(kind, {
			hipLeft = view.hipLeft.WorldPosition,
			hipRight = view.hipRight.WorldPosition,
			footLeft = view.footLeft.Position,
			footRight = view.footRight.Position,
			look = cf.LookVector,
			up = cf.UpVector,
		}, side, p)
	end
	local right = view.root.CFrame.RightVector
	local n = math.min(#strokes, #view.slots)
	for i = 1, n do
		local s, slot = strokes[i], view.slots[i]
		-- Attachment Axis = its X (RightVector); `right` is perpendicular to every stroke's swing plane
		slot.a0.CFrame = CFrame.fromMatrix(s.p0, s.t0, right)
		slot.a1.CFrame = CFrame.fromMatrix(s.p1, s.t1, right)
		slot.beam.CurveSize0, slot.beam.CurveSize1 = s.c0, s.c1
		slot.beam.Width0, slot.beam.Width1 = s.w0, s.w1
		slot.beam.Enabled = true
	end
	for i = n + 1, view.shown do
		view.slots[i].beam.Enabled = false
	end
	view.shown = n
end

-- Removes the view's Instances (its character left the world).
function RunSmearView.destroy(view: View)
	for _, slot in view.slots do
		slot.a0:Destroy()
		slot.a1:Destroy()
	end
	view.folder:Destroy()
end

return RunSmearView
