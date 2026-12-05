--!strict
-- SfxPlayer (T-189 part C; the game-sfx skill's `sound_spec.py --helper` template, cut to Config.Audio): pooled,
-- client-only, cosmetic sound playback.
--   * SoundGroups Effects / Crowd / UI under SoundService (SfxPlayer.group, made on first use, so a controller that
--     Inits before this one can route its own Sounds through them);
--   * one pool of Sounds per uploaded take (Config.Audio.Pool each), made once in Init: no per-play Instance;
--   * a take picked at random, never the same one twice in a row (SfxMath.pick);
--   * positional banks play on pooled Attachments under Terrain (3D), the others in SoundService (2D);
--   * the crowd ducks under a heavy spike or a stuff (SfxPlayer:Duck; SfxMath.duckDb on the Crowd group's volume);
--   * T-199: a `Loop` bank (the crowd bed) is one looped Sound, always playing once uploaded; its gain follows the
--     rally intensity (SfxPlayer:SetBed, eased by RallyAudio.slew so a new rally never jumps it).
-- A bank whose Ids are all "" (not uploaded yet, T-189 part A) plays nothing and Play returns false, so the caller can
-- fall back to its built-in sound. Group volumes follow the EffectsVolume / CrowdVolume / UIVolume / SoundVolume settings.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local RallyAudio = require(ReplicatedStorage.Shared.RallyAudio)
local SfxMath = require(ReplicatedStorage.Shared.SfxMath)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

local FB = Config.Feedback

type BankSpec = { Ids: { string }, Group: string, Volume: number, Positional: boolean?, Loop: boolean? }
type Voice = { sound: Sound, attachment: Attachment? }
type Bank = { spec: BankSpec, takes: { { Voice } }, next: { number }, last: number? }

local SfxPlayer = {}

local GROUP_SLIDER: { [string]: string } =
	{ Effects = "EffectsVolume", Crowd = "CrowdVolume", UI = "UIVolume" }

local groups: { [string]: SoundGroup } = {}
local banks: { [string]: Bank } = {}
local rng = Random.new()
local duckAt: number? = nil -- os.clock() of the last duck start (cosmetic clock, like the camera kick)
-- T-199: the looped crowd bed (nil until its take is uploaded), its bank volume, its current and target gain
local bed: Sound? = nil
local bedVolume = 0
local bedGain = RallyAudio.bedGain(0)
local bedTarget = bedGain

local function setting(key: string): number
	local v = ClientSettings.get(key)
	return if type(v) == "number" then v else 0
end

-- The SoundGroup `name` (Effects / Crowd / UI), made on first use.
function SfxPlayer.group(name: string): SoundGroup
	local found = groups[name]
	if found then
		return found
	end
	local g = Instance.new("SoundGroup")
	g.Name = `Net{name}`
	g.Volume = SfxMath.groupVolume(name, setting(GROUP_SLIDER[name] or ""), setting("SoundVolume"), 0)
	g.Parent = SoundService
	groups[name] = g
	return g
end

local function applyVolumes(now: number)
	local db = SfxMath.duckDb(if duckAt then now - duckAt else nil)
	for name, slider in GROUP_SLIDER do
		local g = SfxPlayer.group(name)
		local v = SfxMath.groupVolume(
			name,
			setting(slider),
			setting("SoundVolume"),
			if name == "Crowd" then db else 0
		)
		if g.Volume ~= v then
			g.Volume = v
		end
	end
end

local function newVoice(name: string, spec: BankSpec, id: string): Voice
	local s = Instance.new("Sound")
	s.Name = name
	s.SoundId = id
	s.SoundGroup = SfxPlayer.group(spec.Group)
	if spec.Positional == false then
		s.Parent = SoundService
		return { sound = s, attachment = nil }
	end
	local a = Instance.new("Attachment")
	a.Name = `NetSfx{name}`
	a.Parent = Workspace.Terrain
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = FB.RollOffMinDistance
	s.RollOffMaxDistance = FB.RollOffMaxDistance
	s.Parent = a
	return { sound = s, attachment = a }
end

-- Play one take of bank `name` at `pos` (ignored by a 2D bank) with this `volume` (0..1, master already in for
-- Effects) and `pitch` (PlaybackSpeed). Returns false when the bank has no uploaded take (or no volume).
function SfxPlayer:Play(name: string, pos: Vector3?, volume: number, pitch: number): boolean
	local bank = banks[name]
	if not bank or #bank.takes == 0 then
		return false
	end
	if not (volume > 0) then
		return true -- muted, not missing: the caller must not fall back to a louder sound
	end
	local i = SfxMath.pick(#bank.takes, bank.last, rng:NextNumber()) :: number
	bank.last = i
	local voices = bank.takes[i]
	bank.next[i] = bank.next[i] % #voices + 1
	local voice = voices[bank.next[i]]
	if voice.attachment and pos then
		voice.attachment.WorldPosition = pos
	end
	local s = voice.sound
	s.Volume = math.clamp(volume, 0, 1)
	s.PlaybackSpeed = pitch
	s.TimePosition = 0
	s:Play()
	return true
end

-- T-199: the crowd bed's gain (RallyAudio.bedGain of the rally intensity); eased toward it every frame.
function SfxPlayer:SetBed(gain: number)
	bedTarget = math.clamp(gain, 0, 1)
end

-- Duck the crowd (SfxMath.duckDb from now).
function SfxPlayer:Duck()
	duckAt = os.clock()
end

function SfxPlayer:Init()
	for name in GROUP_SLIDER do
		SfxPlayer.group(name)
	end
	local toLoad: { Instance } = {}
	for name, spec in (Config.Audio.Banks :: any) :: { [string]: BankSpec } do
		local bank: Bank = { spec = spec, takes = {}, next = {}, last = nil }
		if spec.Loop then
			-- T-199: one looped Sound (the first uploaded take), not a pool; Play never picks it
			local first = SfxMath.uploaded(spec.Ids)[1]
			if first and not bed then
				local s = Instance.new("Sound")
				s.Name = name
				s.SoundId = spec.Ids[first]
				s.SoundGroup = SfxPlayer.group(spec.Group)
				s.Looped = true
				s.Parent = SoundService
				bed, bedVolume = s, spec.Volume
				table.insert(toLoad, s)
			end
			banks[name] = bank
			continue
		end
		for _, i in SfxMath.uploaded(spec.Ids) do
			local voices = {}
			for v = 1, Config.Audio.Pool do
				local voice = newVoice(`{name}{i}_{v}`, spec, spec.Ids[i])
				table.insert(voices, voice)
				table.insert(toLoad, voice.sound)
			end
			table.insert(bank.takes, voices)
			table.insert(bank.next, 0)
		end
		banks[name] = bank
	end
	if #toLoad > 0 then
		-- load before the first play (the first play of an unloaded Sound is late or silent)
		task.spawn(function()
			ContentProvider:PreloadAsync(toLoad, function(id: string, status: Enum.AssetFetchStatus)
				if status ~= Enum.AssetFetchStatus.Success then
					warn(`SfxPlayer: {id} {status.Name}`)
				end
			end)
		end)
	end
end

function SfxPlayer:Start()
	applyVolumes(os.clock())
	ClientSettings.Changed:Connect(function(key: string)
		if key == "SoundVolume" or key == "EffectsVolume" or key == "CrowdVolume" or key == "UIVolume" then
			applyVolumes(os.clock())
		end
	end)
	local bedSound = bed
	if bedSound then
		bedSound.Volume = bedVolume * bedGain
		bedSound:Play()
	end
	-- per frame only while a duck is running (and once after it, back to 0 dB), and while the bed's gain moves
	RunService.Heartbeat:Connect(PerfProbe.wrap("SfxPlayer.duck", function(dt: number)
		if bedSound and bedGain ~= bedTarget then
			bedGain = RallyAudio.slew(bedGain, bedTarget, dt)
			bedSound.Volume = bedVolume * bedGain
		end
		local at = duckAt
		if at == nil then
			return
		end
		local now = os.clock()
		applyVolumes(now)
		if SfxMath.duckDb(now - at) == 0 and now - at > 0 then
			duckAt = nil
		end
	end))
end

return SfxPlayer
