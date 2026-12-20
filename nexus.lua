-- Luau | Flizer v2.5 launcher | Roblox client | Delta executor (Android / iOS / PC)
-- Embeds the full script so Settings > Auto Execute can save a copy of itself. Run this file.
local env = (getgenv and getgenv()) or _G
local SRC = [==[
-- Luau | Roblox client-side script | Delta executor (Android / iOS / PC) | Flizer v2.0
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")

local lp = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G

if env.Flizer then
	pcall(env.Flizer.unload)
end

-- ===== config: every tunable / game-dependent value lives here =====
-- nil = UNSET (never a guessed value). Gated features stay visibly locked until the value is filled in.
local CFG = {
	title = "Flizer",
	research_ui = false, -- true re-adds the dump / remote-log / scan buttons (research is done for skins)
	toggle_key = Enum.KeyCode.RightShift,
	fly_up_key = Enum.KeyCode.E,
	fly_down_key = Enum.KeyCode.Q,
	config_folder = "Flizer",
	config_file = "Flizer/config.json",
	credits = { "TRXGizmo", "unknownbyz", "Ultexxx", "uhimlimited" },

	fly = { val = 60, min = 10, max = 300, step = 10 },
	walk = { val = 50, min = 16, max = 300, step = 10 },
	spin = { val = 20, min = 5, max = 200, step = 5 },
	scale = { val = 1, min = 0.6, max = 1.4, step = 0.1 },

	walkfling_mult = 10000, -- uncalibrated
	fling_time = 3,
	fling_done_speed = 300,
	fling_lin = Vector3.new(9e7, 9e8, 9e7), -- uncalibrated
	fling_ang = Vector3.new(9e8, 9e8, 9e8), -- uncalibrated
	drag_threshold = 6,
	taptp = { max_time = 0.3, max_move = 14, range = 2000, lift = 3 },
	bighead_scale = 3,
	esp_color = Color3.fromRGB(255, 70, 70),

	-- game detection: matched against the place's product name (lowercase, plain find). place_id = nil -> unset.
	games = {
		{
			key = "rivals",
			label = "Rivals",
			match = "rivals",
			place_id = 17625359962, -- lobby place, from the '# game:' header of scan_rivals.txt
			-- instances that exist in every Rivals place (lobby, duels, subrooms); from scan_rivals.txt / dump_rivals.txt
			fingerprint = { "Modules.CosmeticLibrary", "Remotes.Data.EquipCosmetic" },
		},
		{ key = "nds", label = "Natural Disaster Survival", match = "natural disaster survival", place_id = nil },
	},

	-- Rivals aimbot (generic camera aim, NOT game-specific). Values uncalibrated.
	-- smooth: 1 = instant, higher = slower. reaction: ms before locking a newly acquired target.
	aim = {
		smooth = { val = 5, min = 1, max = 30, step = 1 },
		reaction = { val = 100, min = 0, max = 500, step = 25 },
		fov = { val = 150, min = 30, max = 500, step = 10 },
		parts = { -- standard Roblox rig part names (R15 / R6), not game-specific
			Head = { "Head" },
			Body = { "UpperTorso", "Torso", "HumanoidRootPart" },
		},
		predict = { val = 0, min = 0, max = 300, step = 10 }, -- ms of target-velocity lead (uncalibrated)
		turn = { val = 540, min = 60, max = 1440, step = 60 }, -- deg/s camera turn cap, Humanize only
		sticky_mult = 1.4, -- keep the current target until it leaves FOV * this
		wall_peel = 4, -- how many non-solid parts the wall check may see through
	},
	-- silent aim: redirects client-side raycasts made by the GAME's scripts (needs hookmetamethod)
	silent = {
		origin_radius = 20, -- uncalibrated: only redirect rays starting this close to the camera
		hit = { val = 100, min = 5, max = 100, step = 5 }, -- % of game raycasts that get redirected
		-- wall bang: game rays that look like shots (long + aimed where you look, or redirected) only see other players' characters
		wallbang_min_len = 20, -- uncalibrated
		wallbang_align = 0.98, -- uncalibrated: cos(angle) between the ray and your camera look vector
	},
	-- Rivals paths taken from the user's scan_rivals.txt (place 17625359962). Roots: RS = ReplicatedStorage, PS = lp.PlayerScripts
	rivals = {
		data_remotes = "Remotes.Data", -- under ReplicatedStorage
		cosmetic_lib = "Modules.CosmeticLibrary", -- under ReplicatedStorage; function names below are from dump_rivals.txt
		owns_funcs = {
			"OwnsCosmetic",
			"OwnsCosmeticForSomething",
			"OwnsCosmeticForWeapon",
			"OwnsCosmeticNormally",
			"OwnsCosmeticUniversally",
		},
		dump_targets = {
			{ root = "RS", path = "Modules.CosmeticLibrary" },
			{ root = "PS", path = "Modules.UserInterface.Equipment.EquipmentState" },
			{ root = "PS", path = "Modules.UserInterface.Equipment.Interface.Customize.Cosmetics" },
			{ root = "PS", path = "Modules.CosmeticSlot" },
			{ root = "PS", path = "Modules.SkinHologram" },
			{ root = "PS", path = "Modules.WrapGroupObject" },
			{ root = "PS", path = "Controllers.WrapController" },
		},
	},
	-- fire rate: HEURISTIC field matcher over the game's loaded modules (no weapon module path is known yet)
	firerate = {
		mult = { val = 2, min = 1, max = 5, step = 0.25 },
		actions = { "shoot", "fire", "attack" }, -- key must contain one of these ...
		time_words = { "cooldown", "delay", "interval" }, -- ... plus one of these (value is divided by the multiplier)
		rate_words = { "rate", "rpm" }, -- ... or one of these (value is multiplied)
		-- bare keys (no action word) also count when the table path looks weapon-related
		bare_keys = { cooldown = "time", delay = "time", interval = "time", firerate = "rate", fire_rate = "rate", rpm = "rate" },
		path_words = { "weapon", "item", "gun", "fighter", "shoot", "fire" },
		show_scan = true, -- keep the fire-rate scan button until fire rate is confirmed working
		skip_paths = { "cosmetic", "animationlibrary", "soundcallbacks", "effectcallbacks", "patchnotes", "playermodule" },
		max_modules = 600,
		max_nodes = 40000,
		rescan_s = 5,
	},
	-- UNVERIFIED for Delta: candidate loader paths (writefile fails if the folder does not exist, so only real folders get used)
	autoexec_paths = { "autoexec/Flizer.lua", "Autoexecute/Flizer.lua" },

	nds = {
		fall_cap = 25, -- uncalibrated: clamp downward speed when close to ground
		ground_dist = 12,
		scan_limit = 6000, -- max descendants inspected per disaster scan
		disaster_keyword = "disaster", -- heuristic search keyword, not a known game name
		weather_ui_names = nil, -- optional exact GUI names to hide, e.g. { "SomeGuiName" }
		weather_keywords = { "weather" }, -- HEURISTIC: also hide PlayerGui objects whose name contains these
	},

	-- window geometry (landscape)
	ui = { w_frac = 0.86, h_frac = 0.82, min_w = 430, min_h = 250, max_w = 760, max_h = 430, bar_h = 34, side_w = 116 },
}

local T = {
	bg = Color3.fromRGB(16, 16, 22),
	panel = Color3.fromRGB(28, 28, 38),
	panel2 = Color3.fromRGB(40, 40, 54),
	accent = Color3.fromRGB(150, 105, 255),
	text = Color3.fromRGB(235, 235, 245),
	dim = Color3.fromRGB(150, 150, 170),
	off = Color3.fromRGB(70, 70, 88),
	danger = Color3.fromRGB(235, 80, 100),
}

-- ===== state =====
local S = { alive = true, toast_id = 0 }
local ON = {} -- feature key -> bool
local Mods = {} -- feature key -> { views, set, gated, game, setting, on_change }
local steppers = {} -- key -> { c, refresh, on_change }
local conns = {}
local UI = { h = 0.717, s = 0.588, v = 1, gradient = false }
local cur_game = nil

local function track(c)
	conns[#conns + 1] = c
	return c
end

local function warnf(...)
	warn("[Flizer]", ...)
end

local function get_cam()
	return Workspace.CurrentCamera
end

local function get_parts()
	local c = lp.Character
	if not c then
		return nil
	end
	local hum = c:FindFirstChildOfClass("Humanoid")
	local root = c:FindFirstChild("HumanoidRootPart")
	if hum and root and hum.Health > 0 then
		return c, hum, root
	end
	return nil
end

local function is_pointer(i)
	return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end

local function to_screen(p) -- InputObject.Position excludes the GUI inset; our ScreenGui ignores it
	local inset = GuiService:GetGuiInset()
	return Vector2.new(p.X, p.Y) + inset
end

local function round(x, places)
	local m = 10 ^ (places or 0)
	return math.floor(x * m + 0.5) / m
end

local toast
local function notify(msg)
	if not toast then
		return
	end
	S.toast_id = S.toast_id + 1
	local id = S.toast_id
	toast.Text = msg
	toast.Visible = true
	task.delay(2.2, function()
		if S.toast_id == id and toast then
			toast.Visible = false
		end
	end)
end

-- ===== features (logic only; UI wires into these) =====
local fly = { bv = nil, bg = nil, up = false, down = false }
local float = { bv = nil }
local spin = { bav = nil }
local wf = { run = false }
local fling = { busy = false }
local speed_orig = nil
local rgb_orig = setmetatable({}, { __mode = "k" })
local bighead = { hs = nil, hs_orig = nil, head = nil, size_orig = nil }

local function destroy_ref(t, k)
	if t[k] then
		t[k]:Destroy()
		t[k] = nil
	end
end

-- fly: camera-relative; MoveDirection (thumbstick / WASD) projected on camera + vertical buttons
local function fly_clear()
	destroy_ref(fly, "bv")
	destroy_ref(fly, "bg")
end

local function fly_stop()
	fly_clear()
	local _, hum = get_parts()
	if hum then
		hum.PlatformStand = false
	end
end

local function fly_step(hum, root)
	if not fly.bv or fly.bv.Parent ~= root or not fly.bg or fly.bg.Parent ~= root then
		fly_clear()
		local bv = Instance.new("BodyVelocity")
		bv.MaxForce = Vector3.new(1e9, 1e9, 1e9)
		bv.Velocity = Vector3.zero
		bv.Parent = root
		local bg = Instance.new("BodyGyro")
		bg.MaxTorque = Vector3.new(1e9, 1e9, 1e9)
		bg.P = 1e4
		bg.D = 500
		bg.CFrame = root.CFrame
		bg.Parent = root
		fly.bv, fly.bg = bv, bg
	end
	hum.PlatformStand = true
	local cam = get_cam()
	if not cam then
		return
	end
	local cf = cam.CFrame
	local flat = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
	local rflat = Vector3.new(cf.RightVector.X, 0, cf.RightVector.Z)
	local move = hum.MoveDirection
	local f, r = 0, 0
	if flat.Magnitude > 1e-3 then
		f = move:Dot(flat.Unit)
	end
	if rflat.Magnitude > 1e-3 then
		r = move:Dot(rflat.Unit)
	end
	local v = cf.LookVector * f + cf.RightVector * r
	v = v + Vector3.new(0, (fly.up and 1 or 0) - (fly.down and 1 or 0), 0)
	if v.Magnitude > 1 then
		v = v.Unit
	end
	fly.bv.Velocity = v * CFG.fly.val
	if ON.spin then
		fly.bg.MaxTorque = Vector3.zero
	else
		fly.bg.MaxTorque = Vector3.new(1e9, 1e9, 1e9)
		if flat.Magnitude > 1e-3 then
			fly.bg.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
		end
	end
end

local function float_step(root)
	if not float.bv or float.bv.Parent ~= root then
		destroy_ref(float, "bv")
		local bv = Instance.new("BodyVelocity")
		bv.MaxForce = Vector3.new(0, 1e9, 0)
		bv.Velocity = Vector3.zero
		bv.Parent = root
		float.bv = bv
	end
end

local function spin_step(root)
	if not spin.bav or spin.bav.Parent ~= root then
		destroy_ref(spin, "bav")
		local b = Instance.new("BodyAngularVelocity")
		b.MaxTorque = Vector3.new(0, 1e9, 0)
		b.P = 1e4
		b.Parent = root
		spin.bav = b
	end
	spin.bav.AngularVelocity = Vector3.new(0, CFG.spin.val, 0)
end

local function speed_restore()
	local _, hum = get_parts()
	if hum then
		hum.WalkSpeed = speed_orig or 16
	end
end

local function walkfling_start()
	task.spawn(function()
		local flip = 0.1
		while wf.run and S.alive do
			RunService.Heartbeat:Wait()
			local _, _, root = get_parts()
			if root then
				local v = root.AssemblyLinearVelocity
				root.AssemblyLinearVelocity = v * CFG.walkfling_mult + Vector3.new(0, CFG.walkfling_mult, 0)
				RunService.RenderStepped:Wait()
				if root.Parent then
					root.AssemblyLinearVelocity = v
				end
				RunService.Stepped:Wait()
				if root.Parent then
					root.AssemblyLinearVelocity = v + Vector3.new(0, flip, 0)
					flip = -flip
				end
			end
		end
	end)
end

local fling_offsets = {
	Vector3.new(0, 1.5, 0),
	Vector3.new(0, -1.5, 0),
	Vector3.new(2, 0, 0),
	Vector3.new(-2, 0, 0),
	Vector3.new(0, 0, 2),
	Vector3.new(0, 0, -2),
}

local function fling_run(tp)
	if fling.busy then
		return
	end
	if not tp or tp.Parent ~= Players then
		notify("Pick a player first")
		return
	end
	local _, _, root0 = get_parts()
	if not root0 then
		return
	end
	fling.busy = true
	task.spawn(function()
		local origin = root0.CFrame
		local old_fpd = Workspace.FallenPartsDestroyHeight
		pcall(function()
			Workspace.FallenPartsDestroyHeight = 0 / 0
		end)
		local t0 = os.clock()
		local i = 0
		pcall(function()
			while S.alive and os.clock() - t0 < CFG.fling_time do
				local tc = tp.Character
				local th = tc and tc:FindFirstChildOfClass("Humanoid")
				local troot = tc and tc:FindFirstChild("HumanoidRootPart")
				local _, _, me = get_parts()
				if not (troot and th and th.Health > 0 and me) then
					break
				end
				if troot.AssemblyLinearVelocity.Magnitude > CFG.fling_done_speed then
					break
				end
				i = i % #fling_offsets + 1
				local pred = troot.Position + troot.AssemblyLinearVelocity * 0.1
				me.CFrame = CFrame.new(pred + fling_offsets[i])
				me.AssemblyLinearVelocity = CFG.fling_lin
				me.AssemblyAngularVelocity = CFG.fling_ang
				RunService.Heartbeat:Wait()
			end
		end)
		for _ = 1, 15 do
			local _, _, me = get_parts()
			if not me then
				break
			end
			me.AssemblyLinearVelocity = Vector3.zero
			me.AssemblyAngularVelocity = Vector3.zero
			me.CFrame = origin
			RunService.Heartbeat:Wait()
		end
		pcall(function()
			Workspace.FallenPartsDestroyHeight = old_fpd
		end)
		fling.busy = false
	end)
end

local function teleport_to_player(tp)
	if not tp or tp.Parent ~= Players then
		notify("Pick a player first")
		return
	end
	local _, _, me = get_parts()
	local troot = tp.Character and tp.Character:FindFirstChild("HumanoidRootPart")
	if not me or not troot then
		notify("Target or you has no character")
		return
	end
	me.CFrame = CFrame.new(troot.Position + Vector3.new(0, 3, 0))
end

-- fun (local player only)
local function rgb_step(char)
	local c = Color3.fromHSV((os.clock() * 0.5) % 1, 1, 1)
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
			if rgb_orig[d] == nil then
				rgb_orig[d] = d.Color
			end
			d.Color = c
		end
	end
end

local function rgb_restore()
	for part, col in pairs(rgb_orig) do
		if part.Parent then
			part.Color = col
		end
	end
	rgb_orig = setmetatable({}, { __mode = "k" })
end

local function bighead_step(char, hum)
	local hs = hum:FindFirstChild("HeadScale")
	if hs then
		if bighead.hs ~= hs then
			bighead.hs = hs
			bighead.hs_orig = hs.Value
		end
		if hs.Value ~= CFG.bighead_scale then
			hs.Value = CFG.bighead_scale
		end
		return
	end
	local head = char:FindFirstChild("Head")
	if head then
		if bighead.head ~= head then
			bighead.head = head
			bighead.size_orig = head.Size
		end
		local want = bighead.size_orig * CFG.bighead_scale
		if head.Size ~= want then
			head.Size = want
		end
	end
end

local function bighead_restore()
	if bighead.hs and bighead.hs.Parent and bighead.hs_orig then
		bighead.hs.Value = bighead.hs_orig
	end
	if bighead.head and bighead.head.Parent and bighead.size_orig then
		bighead.head.Size = bighead.size_orig
	end
	bighead.hs, bighead.hs_orig, bighead.head, bighead.size_orig = nil, nil, nil, nil
end

local function ensure_child(root, class, name)
	local o = root:FindFirstChild(name)
	if not o then
		o = Instance.new(class)
		o.Name = name
		o.Parent = root
	end
	return o
end

local function remove_child(name)
	local c = lp.Character
	local root = c and c:FindFirstChild("HumanoidRootPart")
	local o = root and root:FindFirstChild(name)
	if o then
		o:Destroy()
	end
end

local function dance_start()
	local c = lp.Character
	local animate = c and c:FindFirstChild("Animate")
	local pe = animate and animate:FindFirstChild("PlayEmote")
	if not pe then
		return false
	end
	local ok, res = pcall(function()
		return pe:Invoke("dance")
	end)
	return ok and res ~= false
end

local function dance_stop()
	local _, hum = get_parts()
	local animator = hum and hum:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end
	for _, tr in ipairs(animator:GetPlayingAnimationTracks()) do
		local a = tr.Animation
		local n = a and string.lower(a.Name) or ""
		local pn = a and a.Parent and string.lower(a.Parent.Name) or ""
		if n:find("dance", 1, true) or pn == "dance" then
			tr:Stop()
		end
	end
end

-- tap to teleport (short tap only; drags rotate the camera and are ignored)
local tap = { input = nil, t = 0, pos = nil }
track(UserInputService.InputBegan:Connect(function(i, gp)
	if gp or not S.alive or not ON.taptp or not is_pointer(i) then
		return
	end
	tap.input, tap.t, tap.pos = i, os.clock(), Vector2.new(i.Position.X, i.Position.Y)
end))
track(UserInputService.InputEnded:Connect(function(i)
	if not tap.input or not ON.taptp or not S.alive then
		return
	end
	if i.UserInputType ~= tap.input.UserInputType then
		return
	end
	if i.UserInputType == Enum.UserInputType.Touch and i ~= tap.input then
		return
	end
	tap.input = nil
	local p = Vector2.new(i.Position.X, i.Position.Y)
	if os.clock() - tap.t > CFG.taptp.max_time or (p - tap.pos).Magnitude > CFG.taptp.max_move then
		return
	end
	local cam = get_cam()
	local char, _, root = get_parts()
	if not cam or not root then
		return
	end
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = { char }
	local ray = cam:ScreenPointToRay(p.X, p.Y)
	local hit = Workspace:Raycast(ray.Origin, ray.Direction * CFG.taptp.range, rp)
	if hit then
		root.CFrame = CFrame.new(hit.Position + Vector3.new(0, CFG.taptp.lift, 0)) * root.CFrame.Rotation
	end
end))

-- NDS helpers
local nds = { disaster_get = nil, last_scan = 0 }

local function find_disaster_source()
	local kw = CFG.nds.disaster_keyword
	for _, r in ipairs({ ReplicatedStorage, Workspace }) do
		local n = 0
		for k, v in pairs(r:GetAttributes()) do
			if string.lower(k):find(kw, 1, true) then
				return function()
					return r:GetAttribute(k)
				end
			end
		end
		for _, d in ipairs(r:GetDescendants()) do
			n = n + 1
			if n > CFG.nds.scan_limit then
				break
			end
			if d:IsA("StringValue") and string.lower(d.Name):find(kw, 1, true) then
				return function()
					return d.Value
				end
			end
		end
	end
	local pg = lp:FindFirstChildOfClass("PlayerGui")
	if pg then
		local n = 0
		for _, d in ipairs(pg:GetDescendants()) do
			n = n + 1
			if n > CFG.nds.scan_limit then
				break
			end
			if d:IsA("TextLabel") and string.lower(d.Name):find(kw, 1, true) then
				return function()
					return d.Text
				end
			end
		end
	end
	return nil
end

local function read_disaster()
	if nds.disaster_get then
		local ok, v = pcall(nds.disaster_get)
		if ok and v ~= nil and tostring(v) ~= "" then
			return tostring(v)
		end
		nds.disaster_get = nil
	end
	if os.clock() - nds.last_scan > 3 then
		nds.last_scan = os.clock()
		nds.disaster_get = find_disaster_source()
		if nds.disaster_get then
			local ok, v = pcall(nds.disaster_get)
			if ok and v ~= nil and tostring(v) ~= "" then
				return tostring(v)
			end
		end
	end
	return nil
end

local function nofall_step(root)
	local v = root.AssemblyLinearVelocity
	if v.Y < -CFG.nds.fall_cap then
		local rp = RaycastParams.new()
		rp.FilterType = Enum.RaycastFilterType.Exclude
		rp.FilterDescendantsInstances = { lp.Character }
		local hit = Workspace:Raycast(root.Position, Vector3.new(0, -CFG.nds.ground_dist, 0), rp)
		if hit then
			root.AssemblyLinearVelocity = Vector3.new(v.X, -CFG.nds.fall_cap, v.Z)
		end
	end
end

-- ===== gui root =====
local gui = Instance.new("ScreenGui")
gui.Name = HttpService:GenerateGUID(false)
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 999
gui.IgnoreGuiInset = true
local container
do
	local ok = pcall(function()
		container = (gethui and gethui()) or CoreGui
		gui.Parent = container
	end)
	if not ok or not gui.Parent then
		container = lp:WaitForChild("PlayerGui")
		gui.Parent = container
	end
end
local esp_folder = Instance.new("Folder")
esp_folder.Name = HttpService:GenerateGUID(false)
esp_folder.Parent = container

-- ===== ui helpers =====
local function new(class, props, children)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		if k ~= "Parent" then
			o[k] = v
		end
	end
	for _, ch in ipairs(children or {}) do
		ch.Parent = o
	end
	if props.Parent then
		o.Parent = props.Parent
	end
	return o
end

local function corner(r)
	return new("UICorner", { CornerRadius = UDim.new(0, r) })
end

local function stroke(color, thick)
	return new("UIStroke", { Color = color, Thickness = thick, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end

local function tween(o, t, props, style, dir)
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

-- theme: accent binds follow the picked color; "grad" entries show a gradient when enabled
local accent_hooks = {}
local grad_entries = {}

local function bind_accent(obj, prop)
	accent_hooks[#accent_hooks + 1] = function()
		obj[prop] = T.accent
	end
	obj[prop] = T.accent
end

local function bind_grad(obj, prop, off_color)
	local g = new("UIGradient", { Enabled = false, Parent = obj })
	grad_entries[#grad_entries + 1] = { obj = obj, prop = prop, g = g, off = off_color }
end

local function apply_theme()
	local c1 = Color3.fromHSV(UI.h, UI.s, UI.v)
	local c2 = Color3.fromHSV((UI.h + 0.12) % 1, UI.s, UI.v)
	T.accent = c1
	for _, e in ipairs(grad_entries) do
		if UI.gradient then
			e.obj[e.prop] = Color3.new(1, 1, 1)
			e.g.Color = ColorSequence.new(c1, c2)
			e.g.Enabled = true
		else
			e.g.Enabled = false
			e.obj[e.prop] = e.off or c1
		end
	end
	for _, f in ipairs(accent_hooks) do
		f()
	end
end

local function fx_press(btn)
	btn.MouseButton1Down:Connect(function()
		tween(btn, 0.08, { BackgroundTransparency = 0.35 })
	end)
	local function up()
		tween(btn, 0.15, { BackgroundTransparency = 0 })
	end
	btn.MouseButton1Up:Connect(up)
	btn.MouseLeave:Connect(up)
end

local function make_draggable(handle, target, on_tap)
	local dragging, moved = false, false
	local start_pos, start_ui
	handle.InputBegan:Connect(function(i)
		if is_pointer(i) then
			dragging, moved = true, false
			start_pos = i.Position
			start_ui = target.Position
			i.Changed:Connect(function()
				if i.UserInputState == Enum.UserInputState.End then
					dragging = false
					if not moved and on_tap then
						on_tap()
					end
				end
			end)
		end
	end)
	track(UserInputService.InputChanged:Connect(function(i)
		if not dragging then
			return
		end
		if i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch then
			local d = i.Position - start_pos
			if d.Magnitude > CFG.drag_threshold then
				moved = true
			end
			if moved then
				local vp = gui.AbsoluteSize
				local max_x = vp.X - target.AbsoluteSize.X
				local max_y = vp.Y - target.AbsoluteSize.Y
				target.Position = UDim2.fromOffset(
					math.clamp(start_ui.X.Offset + d.X, 0, math.max(max_x, 0)),
					math.clamp(start_ui.Y.Offset + d.Y, 0, math.max(max_y, 0))
				)
			end
		end
	end))
end

-- ===== loading screen =====
local loading = new("CanvasGroup", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = T.bg,
	BorderSizePixel = 0,
	ZIndex = 100,
	Active = true,
	Parent = gui,
})
local load_title = new("TextLabel", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Size = UDim2.fromOffset(300, 60),
	Position = UDim2.new(0.5, 0, 0.5, -30),
	BackgroundTransparency = 1,
	Text = "FLIZER",
	TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.GothamBlack,
	TextSize = 44,
	TextTransparency = 1,
	Parent = loading,
})
local load_title_grad = new("UIGradient", {
	Color = ColorSequence.new(T.accent, Color3.fromRGB(90, 200, 255)),
	Parent = load_title,
})
local load_track = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Size = UDim2.fromOffset(240, 6),
	Position = UDim2.new(0.5, 0, 0.5, 20),
	BackgroundColor3 = T.panel2,
	BorderSizePixel = 0,
	Parent = loading,
}, { corner(3) })
local load_fill = new("Frame", {
	Size = UDim2.fromScale(0, 1),
	BackgroundColor3 = T.accent,
	BorderSizePixel = 0,
	Parent = load_track,
}, { corner(3) })
local load_status = new("TextLabel", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Size = UDim2.fromOffset(300, 20),
	Position = UDim2.new(0.5, 0, 0.5, 42),
	BackgroundTransparency = 1,
	Text = "Starting",
	TextColor3 = T.dim,
	Font = Enum.Font.Gotham,
	TextSize = 13,
	Parent = loading,
})
local load_conn = RunService.Heartbeat:Connect(function()
	load_title_grad.Rotation = (os.clock() * 90) % 360
end)
tween(load_title, 0.6, { TextTransparency = 0 })

local function stage(frac, text)
	load_status.Text = text
	tween(load_fill, 0.35, { Size = UDim2.fromScale(frac, 1) })
	task.wait(0.28)
end

stage(0.12, "Building interface")

-- ===== window =====
local U = CFG.ui
local cam0 = get_cam()
local vp0 = cam0 and cam0.ViewportSize or Vector2.new(850, 400)
local base_w = math.clamp(vp0.X * U.w_frac, U.min_w, U.max_w)
local base_h = math.clamp(vp0.Y * U.h_frac, U.min_h, U.max_h)
local BAR_H, SIDE_W = U.bar_h, U.side_w
local cur_scale = 1
local minimized = false
local window_open = false

local window = new("Frame", {
	Size = UDim2.fromOffset(base_w, base_h),
	Position = UDim2.fromOffset(math.max((vp0.X - base_w) / 2, 0), math.max((vp0.Y - base_h) / 2, 0)),
	BackgroundTransparency = 1,
	Visible = false,
	Parent = gui,
})
local canvas = new("CanvasGroup", {
	Size = UDim2.fromOffset(base_w, base_h),
	BackgroundColor3 = T.bg,
	BorderSizePixel = 0,
	Active = true,
	GroupTransparency = 1,
	Parent = window,
}, { corner(12) })
local uiscale = new("UIScale", { Scale = 1, Parent = canvas })
local win_stroke = stroke(T.accent, 1.5)
win_stroke.Parent = canvas
bind_grad(win_stroke, "Color", nil)

local bar = new("Frame", {
	Size = UDim2.new(1, 0, 0, BAR_H),
	BackgroundColor3 = T.panel,
	BorderSizePixel = 0,
	Parent = canvas,
})
bind_grad(bar, "BackgroundColor3", T.panel)
new("TextLabel", {
	Size = UDim2.new(1, -90, 1, 0),
	Position = UDim2.fromOffset(14, 0),
	BackgroundTransparency = 1,
	Text = CFG.title,
	TextColor3 = T.text,
	Font = Enum.Font.GothamBlack,
	TextSize = 16,
	TextXAlignment = Enum.TextXAlignment.Left,
	Parent = bar,
})
local function bar_button(text, x_off, color)
	local b = new("TextButton", {
		Size = UDim2.fromOffset(28, 24),
		Position = UDim2.new(1, x_off, 0.5, -12),
		BackgroundColor3 = color,
		Text = text,
		TextColor3 = T.text,
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		AutoButtonColor = false,
		Parent = bar,
	}, { corner(7) })
	fx_press(b)
	return b
end
local btn_min = bar_button("-", -68, T.panel2)
local btn_close = bar_button("x", -36, T.danger)

local side = new("ScrollingFrame", {
	Size = UDim2.new(0, SIDE_W, 1, -BAR_H),
	Position = UDim2.fromOffset(0, BAR_H),
	BackgroundColor3 = T.panel,
	BorderSizePixel = 0,
	ScrollBarThickness = 0,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	Parent = canvas,
}, {
	new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
	new("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }),
})
local content = new("Frame", {
	Size = UDim2.new(1, -(SIDE_W + 10), 1, -(BAR_H + 10)),
	Position = UDim2.fromOffset(SIDE_W + 6, BAR_H + 6),
	BackgroundTransparency = 1,
	ClipsDescendants = true,
	Parent = canvas,
})

-- window state helpers
local function window_size_for(h)
	return UDim2.fromOffset(base_w * cur_scale, h * cur_scale)
end

local function reclamp_window()
	local vp = gui.AbsoluteSize
	local w, h = base_w * cur_scale, (minimized and BAR_H or base_h) * cur_scale
	window.Position = UDim2.fromOffset(
		math.clamp(window.Position.X.Offset, 0, math.max(vp.X - w, 0)),
		math.clamp(window.Position.Y.Offset, 0, math.max(vp.Y - h, 0))
	)
end

local function apply_scale()
	local cam = get_cam()
	local vp = cam and cam.ViewportSize or vp0
	cur_scale = math.min(CFG.scale.val, vp.X * 0.98 / base_w, vp.Y * 0.98 / base_h)
	uiscale.Scale = cur_scale
	local h = minimized and BAR_H or base_h
	window.Size = window_size_for(h)
	canvas.Size = UDim2.fromOffset(base_w, h)
	reclamp_window()
end

local function show_window(v)
	if v == window_open then
		return
	end
	window_open = v
	if v then
		window.Visible = true
		canvas.GroupTransparency = 1
		uiscale.Scale = cur_scale * 0.9
		tween(canvas, 0.22, { GroupTransparency = 0 })
		tween(uiscale, 0.28, { Scale = cur_scale }, Enum.EasingStyle.Back)
	else
		tween(canvas, 0.15, { GroupTransparency = 1 })
		tween(uiscale, 0.15, { Scale = cur_scale * 0.9 })
		task.delay(0.17, function()
			if not window_open then
				window.Visible = false
			end
		end)
	end
end

local function set_minimized(v)
	minimized = v
	local h = v and BAR_H or base_h
	tween(window, 0.2, { Size = window_size_for(h) })
	tween(canvas, 0.2, { Size = UDim2.fromOffset(base_w, h) })
	side.Visible = not v
	content.Visible = not v
end

-- ===== pages / tabs =====
local TAB_NAMES = { "Settings", "Movement", "Fun", "Game", "Visual", "Info", "Credits" }
local pages, tabs = {}, {}
local current_tab = nil

local function make_page(name)
	local pg = new("ScrollingFrame", {
		Name = name,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Visible = false,
		Parent = content,
	}, {
		new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
		new("UIPadding", { PaddingBottom = UDim.new(0, 8), PaddingRight = UDim.new(0, 4) }),
	})
	bind_accent(pg, "ScrollBarImageColor3")
	pages[name] = pg
	return pg
end

local function select_tab(name)
	if current_tab == name then
		return
	end
	current_tab = name
	for n, t in pairs(tabs) do
		local on = n == name
		tween(t.btn, 0.18, { BackgroundTransparency = on and 0 or 1, TextColor3 = on and T.text or T.dim })
		tween(t.ind, 0.18, { Size = UDim2.new(0, 3, on and 0.6 or 0, 0) })
	end
	for n, pg in pairs(pages) do
		pg.Visible = n == name
	end
	local pg = pages[name]
	pg.Position = UDim2.fromOffset(20, 0)
	tween(pg, 0.22, { Position = UDim2.fromOffset(0, 0) })
end

for idx, name in ipairs(TAB_NAMES) do
	make_page(name)
	local btn = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundColor3 = T.panel2,
		BackgroundTransparency = 1,
		Text = "   " .. name,
		TextColor3 = T.dim,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		AutoButtonColor = false,
		LayoutOrder = idx,
		Parent = side,
	}, { corner(8) })
	local ind = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.new(0, 3, 0, 0),
		Position = UDim2.new(0, 2, 0.5, 0),
		BorderSizePixel = 0,
		Parent = btn,
	}, { corner(2) })
	bind_accent(ind, "BackgroundColor3")
	btn.Activated:Connect(function()
		select_tab(name)
	end)
	tabs[name] = { btn = btn, ind = ind }
end

-- ===== row builders =====
local order_of = setmetatable({}, { __mode = "k" })
local function next_order(parent)
	order_of[parent] = (order_of[parent] or 0) + 1
	return order_of[parent]
end

local function make_group(parent)
	return new("Frame", {
		Size = UDim2.new(1, -6, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = next_order(parent),
		Parent = parent,
	}, { new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }) })
end

local function add_section(parent, text)
	local l = new("TextLabel", {
		Size = UDim2.new(1, -6, 0, 20),
		BackgroundTransparency = 1,
		Text = string.upper(text),
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = next_order(parent),
		Parent = parent,
	})
	bind_accent(l, "TextColor3")
	return l
end

local function add_text(parent, text, color)
	return new("TextLabel", {
		Size = UDim2.new(1, -6, 0, 22),
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = color or T.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		LayoutOrder = next_order(parent),
		Parent = parent,
	})
end

local update_counts = function() end

local function mod_set(key, v)
	local m = Mods[key]
	if not m or m.gated then
		return
	end
	v = v and true or false
	ON[key] = v
	for _, view in ipairs(m.views) do
		view(v)
	end
	if m.on_change then
		local ok, err = pcall(m.on_change, v)
		if not ok then
			warnf(key, err)
		end
	end
	update_counts()
end

-- opts: on_change, gated (reason string), game ("rivals"/"nds"), setting (bool, not counted as a mod)
local function add_toggle(parent, key, text, opts)
	opts = opts or {}
	local row = new("TextButton", {
		Size = UDim2.new(1, -6, 0, 36),
		BackgroundColor3 = T.panel,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = next_order(parent),
		Parent = parent,
	}, { corner(8) })
	fx_press(row)
	new("TextLabel", {
		Size = UDim2.new(1, -70, 1, 0),
		Position = UDim2.fromOffset(12, 0),
		BackgroundTransparency = 1,
		Text = text .. (opts.gated and "  [locked]" or ""),
		TextColor3 = opts.gated and T.dim or T.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = row,
	})
	local pill = new("Frame", {
		Size = UDim2.fromOffset(40, 20),
		Position = UDim2.new(1, -52, 0.5, -10),
		BackgroundColor3 = T.off,
		Parent = row,
	}, { corner(10) })
	local knob = new("Frame", {
		Size = UDim2.fromOffset(16, 16),
		Position = UDim2.fromOffset(2, 2),
		BackgroundColor3 = Color3.new(1, 1, 1),
		Parent = pill,
	}, { corner(8) })

	if opts.gated then
		pill.BackgroundTransparency = 0.5
		knob.BackgroundTransparency = 0.5
		row.Activated:Connect(function()
			notify(opts.gated)
		end)
		if not Mods[key] then
			Mods[key] = { views = {}, gated = true, game = opts.game }
		end
		return
	end

	local m = Mods[key]
	if not m then
		m = { views = {}, game = opts.game, setting = opts.setting, on_change = opts.on_change }
		Mods[key] = m
		ON[key] = opts.default == true
	end
	local function view(v)
		tween(pill, 0.15, { BackgroundColor3 = v and T.accent or T.off })
		tween(knob, 0.15, { Position = v and UDim2.fromOffset(22, 2) or UDim2.fromOffset(2, 2) })
	end
	m.views[#m.views + 1] = view
	accent_hooks[#accent_hooks + 1] = function()
		pill.BackgroundColor3 = ON[key] and T.accent or T.off
	end
	row.Activated:Connect(function()
		mod_set(key, not ON[key])
	end)
	view(ON[key])
end

local function add_stepper(parent, key, text, c, fmt, on_change)
	fmt = fmt or function(x)
		return tostring(x)
	end
	local row = new("Frame", {
		Size = UDim2.new(1, -6, 0, 36),
		BackgroundColor3 = T.panel,
		LayoutOrder = next_order(parent),
		Parent = parent,
	}, { corner(8) })
	new("TextLabel", {
		Size = UDim2.new(1, -170, 1, 0),
		Position = UDim2.fromOffset(12, 0),
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = T.dim,
		Font = Enum.Font.Gotham,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = row,
	})
	local val = new("TextLabel", {
		Size = UDim2.fromOffset(56, 26),
		Position = UDim2.new(1, -100, 0.5, -13),
		BackgroundTransparency = 1,
		Text = fmt(c.val),
		TextColor3 = T.text,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		Parent = row,
	})
	local function refresh()
		val.Text = fmt(c.val)
	end
	local function change(delta)
		c.val = round(math.clamp(c.val + delta * c.step, c.min, c.max), 3)
		refresh()
		if on_change then
			on_change(c.val)
		end
	end
	local function mk(label, x, delta)
		local b = new("TextButton", {
			Size = UDim2.fromOffset(30, 26),
			Position = UDim2.new(1, x, 0.5, -13),
			BackgroundColor3 = T.panel2,
			Text = label,
			TextColor3 = T.text,
			Font = Enum.Font.GothamBold,
			TextSize = 16,
			AutoButtonColor = false,
			Parent = row,
		}, { corner(7) })
		fx_press(b)
		b.Activated:Connect(function()
			change(delta)
		end)
	end
	mk("-", -132, -1)
	mk("+", -42, 1)
	steppers[key] = { c = c, refresh = refresh, on_change = on_change }
end

local function add_button(parent, text, color, cb, accent)
	local b = new("TextButton", {
		Size = UDim2.new(1, -6, 0, 34),
		BackgroundColor3 = color,
		Text = text,
		TextColor3 = T.text,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		AutoButtonColor = false,
		LayoutOrder = next_order(parent),
		Parent = parent,
	}, { corner(8) })
	if accent then
		bind_accent(b, "BackgroundColor3")
	end
	fx_press(b)
	b.Activated:Connect(cb)
	return b
end

-- player dropdown (collapsible list of every player)
local dropdowns = {}
local function add_player_dropdown(parent)
	local sel = { player = nil }
	local open = false
	local box = new("Frame", {
		Size = UDim2.new(1, -6, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = next_order(parent),
		Parent = parent,
	}, { new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) })
	local head = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = T.panel,
		Text = "",
		AutoButtonColor = false,
		LayoutOrder = 1,
		Parent = box,
	}, { corner(8) })
	fx_press(head)
	local head_lbl = new("TextLabel", {
		Size = UDim2.new(1, -40, 1, 0),
		Position = UDim2.fromOffset(12, 0),
		BackgroundTransparency = 1,
		Text = "Select player",
		TextColor3 = T.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = head,
	})
	local arrow = new("TextLabel", {
		Size = UDim2.fromOffset(24, 34),
		Position = UDim2.new(1, -30, 0, 0),
		BackgroundTransparency = 1,
		Text = "v",
		TextColor3 = T.dim,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		Parent = head,
	})
	local list = new("ScrollingFrame", {
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundColor3 = T.panel,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ClipsDescendants = true,
		Visible = false,
		LayoutOrder = 2,
		Parent = box,
	}, {
		corner(8),
		new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.Name }),
		new("UIPadding", {
			PaddingTop = UDim.new(0, 4),
			PaddingLeft = UDim.new(0, 4),
			PaddingRight = UDim.new(0, 8),
			PaddingBottom = UDim.new(0, 4),
		}),
	})
	local buttons = {}
	local function paint()
		for p, b in pairs(buttons) do
			b.BackgroundColor3 = (p == sel.player) and T.accent or T.panel2
		end
		head_lbl.Text = sel.player and (sel.player.DisplayName .. " (@" .. sel.player.Name .. ")") or "Select player"
	end
	accent_hooks[#accent_hooks + 1] = paint
	local function set_open(v)
		open = v
		arrow.Text = v and "^" or "v"
		if v then
			list.Visible = true
			tween(list, 0.2, { Size = UDim2.new(1, 0, 0, 110) })
		else
			tween(list, 0.15, { Size = UDim2.new(1, 0, 0, 0) })
			task.delay(0.16, function()
				if not open then
					list.Visible = false
				end
			end)
		end
	end
	head.Activated:Connect(function()
		set_open(not open)
	end)
	local function add(p)
		if p == lp or buttons[p] then
			return
		end
		local b = new("TextButton", {
			Name = string.lower(p.Name),
			Size = UDim2.new(1, 0, 0, 26),
			BackgroundColor3 = T.panel2,
			Text = p.DisplayName .. " (@" .. p.Name .. ")",
			TextColor3 = T.text,
			Font = Enum.Font.Gotham,
			TextSize = 12,
			TextTruncate = Enum.TextTruncate.AtEnd,
			AutoButtonColor = false,
			Parent = list,
		}, { corner(6) })
		b.Activated:Connect(function()
			sel.player = p
			paint()
			set_open(false)
		end)
		buttons[p] = b
		paint()
	end
	local function remove(p)
		if buttons[p] then
			buttons[p]:Destroy()
			buttons[p] = nil
		end
		if sel.player == p then
			sel.player = nil
		end
		paint()
	end
	dropdowns[#dropdowns + 1] = { add = add, remove = remove }
	for _, p in ipairs(Players:GetPlayers()) do
		add(p)
	end
	return sel
end

track(Players.PlayerAdded:Connect(function(p)
	for _, d in ipairs(dropdowns) do
		d.add(p)
	end
end))
track(Players.PlayerRemoving:Connect(function(p)
	for _, d in ipairs(dropdowns) do
		d.remove(p)
	end
end))

-- color picker (SV square + hue bar)
local picker_refresh = function() end
local function build_picker(parent, page)
	local holder = new("Frame", {
		Size = UDim2.new(1, -6, 0, 150),
		BackgroundColor3 = T.panel,
		LayoutOrder = next_order(parent),
		Parent = parent,
	}, { corner(8) })
	local sv = new("Frame", {
		Size = UDim2.fromOffset(170, 120),
		Position = UDim2.fromOffset(12, 15),
		BackgroundColor3 = Color3.fromHSV(UI.h, 1, 1),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Active = true,
		Parent = holder,
	}, { corner(6) })
	new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Parent = sv,
	}, { new("UIGradient", { Transparency = NumberSequence.new(0, 1) }) })
	new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Parent = sv,
	}, { new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0) }) })
	local sv_knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(12, 12),
		BackgroundTransparency = 1,
		ZIndex = 3,
		Parent = sv,
	}, { corner(6), stroke(Color3.new(1, 1, 1), 2) })

	local hue = new("Frame", {
		Size = UDim2.fromOffset(18, 120),
		Position = UDim2.fromOffset(192, 15),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Active = true,
		Parent = holder,
	}, { corner(6) })
	local keys = {}
	for k = 0, 6 do
		keys[#keys + 1] = ColorSequenceKeypoint.new(k / 6, Color3.fromHSV((k % 6) / 6, 1, 1))
	end
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(keys), Parent = hue })
	local hue_knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.new(1, 6, 0, 6),
		Position = UDim2.fromScale(0.5, 0),
		BackgroundTransparency = 1,
		ZIndex = 3,
		Parent = hue,
	}, { corner(3), stroke(Color3.new(1, 1, 1), 2) })

	local swatch = new("Frame", {
		Size = UDim2.fromOffset(60, 60),
		Position = UDim2.fromOffset(224, 15),
		BackgroundColor3 = T.accent,
		BorderSizePixel = 0,
		Parent = holder,
	}, { corner(8) })
	local hex = new("TextLabel", {
		Size = UDim2.fromOffset(60, 20),
		Position = UDim2.fromOffset(224, 80),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = T.dim,
		Font = Enum.Font.Code,
		TextSize = 12,
		Parent = holder,
	})

	picker_refresh = function()
		sv.BackgroundColor3 = Color3.fromHSV(UI.h, 1, 1)
		sv_knob.Position = UDim2.fromScale(UI.s, 1 - UI.v)
		hue_knob.Position = UDim2.fromScale(0.5, UI.h)
		local c = Color3.fromHSV(UI.h, UI.s, UI.v)
		swatch.BackgroundColor3 = c
		hex.Text = "#" .. c:ToHex()
	end

	local mode = nil
	local function upd(i)
		local p = to_screen(i.Position)
		if mode == "sv" then
			local rx = math.clamp((p.X - sv.AbsolutePosition.X) / math.max(sv.AbsoluteSize.X, 1), 0, 1)
			local ry = math.clamp((p.Y - sv.AbsolutePosition.Y) / math.max(sv.AbsoluteSize.Y, 1), 0, 1)
			UI.s, UI.v = rx, 1 - ry
		elseif mode == "hue" then
			UI.h = math.clamp((p.Y - hue.AbsolutePosition.Y) / math.max(hue.AbsoluteSize.Y, 1), 0, 0.999)
		end
		apply_theme()
		picker_refresh()
	end
	local function begin(m)
		return function(i)
			if is_pointer(i) then
				mode = m
				page.ScrollingEnabled = false
				upd(i)
			end
		end
	end
	sv.InputBegan:Connect(begin("sv"))
	hue.InputBegan:Connect(begin("hue"))
	track(UserInputService.InputChanged:Connect(function(i)
		if mode and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			upd(i)
		end
	end))
	track(UserInputService.InputEnded:Connect(function(i)
		if mode and is_pointer(i) then
			mode = nil
			page.ScrollingEnabled = true
		end
	end))
	picker_refresh()
end

-- ===== visuals: ESP =====
local esp_objs = {}
local tracer_layer = new("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Parent = gui,
})

local function esp_destroy(o)
	for _, k in ipairs({ "hl", "box", "name", "tracer" }) do
		if o[k] then
			o[k]:Destroy()
			o[k] = nil
		end
	end
end

local function esp_update(p, o, cam, col)
	local ch = p.Character
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not (root and hum and hum.Health > 0) then
		esp_destroy(o)
		return
	end
	if ON.chams then
		if not o.hl or o.hl.Adornee ~= ch then
			if o.hl then
				o.hl:Destroy()
			end
			o.hl = new("Highlight", {
				Adornee = ch,
				FillTransparency = 0.5,
				OutlineTransparency = 0,
				DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
				Parent = esp_folder,
			})
		end
		o.hl.FillColor, o.hl.OutlineColor = col, col
	elseif o.hl then
		o.hl:Destroy()
		o.hl = nil
	end
	if ON.box then
		if not o.box or o.box.Adornee ~= root then
			if o.box then
				o.box:Destroy()
			end
			o.box = new("BillboardGui", {
				Adornee = root,
				AlwaysOnTop = true,
				Size = UDim2.new(4, 0, 6, 0),
				Parent = esp_folder,
			})
			o.box_stroke = new("UIStroke", { Thickness = 1.5 })
			new("Frame", {
				BackgroundTransparency = 1,
				Size = UDim2.fromScale(1, 1),
				Parent = o.box,
			}, { o.box_stroke })
		end
		o.box_stroke.Color = col
	elseif o.box then
		o.box:Destroy()
		o.box = nil
	end
	if ON.nameesp then
		if not o.name or o.name.Adornee ~= root then
			if o.name then
				o.name:Destroy()
			end
			o.name = new("BillboardGui", {
				Adornee = root,
				AlwaysOnTop = true,
				Size = UDim2.fromOffset(200, 18),
				StudsOffset = Vector3.new(0, 3.6, 0),
				Parent = esp_folder,
			})
			o.name_lbl = new("TextLabel", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamBold,
				TextSize = 13,
				TextStrokeTransparency = 0,
				Parent = o.name,
			})
		end
		local dist = math.floor((cam.CFrame.Position - root.Position).Magnitude)
		o.name_lbl.Text = p.DisplayName .. " [" .. dist .. "]"
		o.name_lbl.TextColor3 = col
	elseif o.name then
		o.name:Destroy()
		o.name = nil
	end
	if ON.tracers then
		local sp, onscreen = cam:WorldToViewportPoint(root.Position)
		if sp.Z > 0 then
			if not o.tracer then
				o.tracer = new("Frame", {
					AnchorPoint = Vector2.new(0.5, 0.5),
					BorderSizePixel = 0,
					Parent = tracer_layer,
				})
			end
			local vp = cam.ViewportSize
			local a = Vector2.new(vp.X / 2, vp.Y)
			local b = Vector2.new(sp.X, sp.Y)
			local d = b - a
			o.tracer.Visible = true
			o.tracer.BackgroundColor3 = col
			o.tracer.Size = UDim2.fromOffset(d.Magnitude, 1.5)
			o.tracer.Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2)
			o.tracer.Rotation = math.deg(math.atan2(d.Y, d.X))
		elseif o.tracer then
			o.tracer.Visible = false
		end
	elseif o.tracer then
		o.tracer:Destroy()
		o.tracer = nil
	end
end

track(RunService.RenderStepped:Connect(function()
	if not S.alive then
		return
	end
	if not ON.esp then
		for p, o in pairs(esp_objs) do
			esp_destroy(o)
			esp_objs[p] = nil
		end
		return
	end
	local cam = get_cam()
	if not cam then
		return
	end
	local col = ON.rainbow and Color3.fromHSV((os.clock() * 0.4) % 1, 1, 1) or CFG.esp_color
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= lp then
			local o = esp_objs[p]
			if not o then
				o = {}
				esp_objs[p] = o
			end
			esp_update(p, o, cam, col)
		end
	end
end))
track(Players.PlayerRemoving:Connect(function(p)
	if esp_objs[p] then
		esp_destroy(esp_objs[p])
		esp_objs[p] = nil
	end
end))

-- ===== aimbot + silent aim target selection (Rivals tab) =====
local AIM = {
	part = "Head",
	player = nil,
	acquired = 0,
	stats = {},
	jitter = Vector3.zero,
	jitter_goal = Vector3.zero,
	next_roll = 0,
}
local silent = { hooked = false, target = nil, point = nil, chars = {}, seen = 0, redirected = 0, wallbanged = 0, wb_hits = 0 }

local fov_circle = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Size = UDim2.fromOffset(CFG.aim.fov.val * 2, CFG.aim.fov.val * 2),
	Position = UDim2.fromScale(0.5, 0.5),
	BackgroundTransparency = 1,
	Visible = false,
	Parent = gui,
}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }), stroke(Color3.new(1, 1, 1), 1) })

local function find_aim_part(ch)
	local names = CFG.aim.parts[AIM.part] or CFG.aim.parts.Head
	for _, n in ipairs(names) do
		local part = ch:FindFirstChild(n)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	return nil
end

-- sees through non-solid / near-invisible parts (hitboxes, effects, our own viewmodel under the camera)
local function visible_part(cam, part, ch)
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { lp.Character, ch, cam }
	local origin = cam.CFrame.Position
	local dir = part.Position - origin
	for _ = 1, CFG.aim.wall_peel do
		rp.FilterDescendantsInstances = ignore
		local hit = Workspace:Raycast(origin, dir, rp)
		if not hit then
			return true
		end
		local inst = hit.Instance
		if inst.CanCollide == false or inst.Transparency >= 0.9 then
			ignore[#ignore + 1] = inst
		else
			return false
		end
	end
	return false
end

local function aim_eval(p, cam, center, fov, st)
	if p == lp then
		return nil
	end
	st.players = st.players + 1
	if ON.teamcheck ~= false and p.Team ~= nil and p.Team == lp.Team then
		st.team = st.team + 1
		return nil
	end
	local ch = p.Character
	if not ch then
		st.nochar = st.nochar + 1
		return nil
	end
	local hum = ch:FindFirstChildOfClass("Humanoid") -- optional: custom rigs may not have one
	if hum and hum.Health <= 0 then
		st.dead = st.dead + 1
		return nil
	end
	local part = find_aim_part(ch)
	if not part then
		st.nopart = st.nopart + 1
		return nil
	end
	local sp = cam:WorldToViewportPoint(part.Position)
	if sp.Z <= 0 then
		st.behind = st.behind + 1
		return nil
	end
	local d = (Vector2.new(sp.X, sp.Y) - center).Magnitude
	if d > fov then
		st.fov = st.fov + 1
		return nil
	end
	if ON.wallcheck ~= false and not ON.wallbang and not visible_part(cam, part, ch) then
		st.wall = st.wall + 1
		return nil
	end
	return part, d
end

-- returns best part + its player; sticks to the current target until it leaves FOV * sticky_mult
local function aim_pick(cam)
	local st = { players = 0, team = 0, nochar = 0, dead = 0, nopart = 0, behind = 0, fov = 0, wall = 0 }
	AIM.stats = st
	local center = cam.ViewportSize / 2
	local fov = CFG.aim.fov.val
	local best, best_p, best_d = nil, nil, math.huge
	for _, p in ipairs(Players:GetPlayers()) do
		local lim = (p == AIM.player) and fov * CFG.aim.sticky_mult or fov
		local part, d = aim_eval(p, cam, center, lim, st)
		if part then
			if p == AIM.player then
				return part, p
			end
			if d < best_d then
				best, best_p, best_d = part, p, d
			end
		end
	end
	return best, best_p
end

-- Humanize: a small offset inside the hit part, re-rolled every 0.3-0.7 s and eased, so aim drifts instead of laser-locking
local function aim_base_point(part, dt)
	local pos = part.Position
	if ON.humanize then
		local now = os.clock()
		if now >= AIM.next_roll then
			AIM.next_roll = now + 0.3 + math.random() * 0.4
			AIM.jitter_goal = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 0.7
		end
		AIM.jitter = AIM.jitter:Lerp(AIM.jitter_goal, 1 - math.exp(-dt * 6))
		local sz = part.Size
		pos = part.CFrame:PointToWorldSpace(Vector3.new(AIM.jitter.X * sz.X, AIM.jitter.Y * sz.Y, AIM.jitter.Z * sz.Z))
	end
	return pos
end

local AIM_BIND = "FlizerAim"
RunService:BindToRenderStep(AIM_BIND, Enum.RenderPriority.Last.Value, function(dt)
	if not S.alive or not (ON.aimbot or ON.silentaim or ON.wallbang) then
		AIM.player, silent.target, silent.point = nil, nil, nil
		return
	end
	local cam = get_cam()
	if not cam or not get_parts() then
		AIM.player, silent.target, silent.point = nil, nil, nil
		return
	end
	if ON.wallbang then
		local chars = {}
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= lp and p.Character then
				chars[#chars + 1] = p.Character
			end
		end
		silent.chars = chars
	end
	local part, plr = aim_pick(cam)
	silent.target = ON.silentaim and part or nil
	silent.point = nil
	if plr ~= AIM.player then
		AIM.player = plr
		AIM.acquired = os.clock()
	end
	if not part then
		return
	end
	local base = aim_base_point(part, dt)
	if ON.silentaim then
		silent.point = base
	end
	if not ON.aimbot or os.clock() - AIM.acquired < CFG.aim.reaction.val / 1000 then
		return
	end
	if ON.holdaim and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
		return
	end
	local point = base
	if CFG.aim.predict.val > 0 then
		local ch = plr.Character
		local root = (ch and ch:FindFirstChild("HumanoidRootPart")) or part
		point = point + root.AssemblyLinearVelocity * (CFG.aim.predict.val / 1000)
	end
	local origin = cam.CFrame.Position
	local want = CFrame.lookAt(origin, point)
	local sm = CFG.aim.smooth.val
	local alpha = sm <= 1 and 1 or math.clamp(dt * 60 / sm, 0, 1)
	if ON.humanize then
		-- ease out near the target + cap turn rate
		local dir = (point - origin).Unit
		local ang = math.acos(math.clamp(cam.CFrame.LookVector:Dot(dir), -1, 1))
		if ang > 1e-4 then
			local step = ang * alpha * math.clamp(ang / 0.12, 0.2, 1)
			step = math.min(step, math.rad(CFG.aim.turn.val) * dt)
			alpha = math.clamp(step / ang, 0, 1)
		end
	end
	cam.CFrame = cam.CFrame:Lerp(want, alpha)
end)

-- silent aim: hook __namecall and bend the direction of raycasts the game itself fires
local silent_supported = hookmetamethod ~= nil and getnamecallmethod ~= nil and checkcaller ~= nil
local RAY_METHODS = {
	FindPartOnRay = true,
	FindPartOnRayWithIgnoreList = true,
	FindPartOnRayWithWhitelist = true,
}

local function silent_install()
	if silent.hooked then
		return true
	end
	if not silent_supported then
		return false
	end
	local wrap = newcclosure or function(f)
		return f
	end
	local old
	local ok = pcall(function()
		old = hookmetamethod(
			game,
			"__namecall",
			wrap(function(self, ...)
				if S.alive and (ON.silentaim or ON.wallbang) and self == Workspace and not checkcaller() then
					local m = getnamecallmethod()
					if m == "Raycast" or RAY_METHODS[m] then
						silent.seen = silent.seen + 1
						local cam = get_cam()
						if cam then
							local args = table.pack(...)
							local changed = false
							local wb_applied = false
							local tgt, pt = silent.target, silent.point
							local redirect = ON.silentaim
								and tgt ~= nil
								and tgt.Parent ~= nil
								and pt ~= nil
								and math.random(1, 100) <= CFG.silent.hit.val
							local look = cam.CFrame.LookVector
							local walls = ON.wallbang and #silent.chars > 0
							if m == "Raycast" then
								local o, d = args[1], args[2]
								if
									typeof(o) == "Vector3"
									and typeof(d) == "Vector3"
									and d.Magnitude > 0
									and (o - cam.CFrame.Position).Magnitude <= CFG.silent.origin_radius
								then
									local did = false
									if redirect then
										args[2] = (pt - o).Unit * d.Magnitude
										silent.redirected = silent.redirected + 1
										did, changed = true, true
									end
									local dir = args[2]
									if walls and (did or (dir.Magnitude >= CFG.silent.wallbang_min_len and dir.Unit:Dot(look) > CFG.silent.wallbang_align)) then
										local rp = RaycastParams.new()
										local orig = args[3]
										if typeof(orig) == "RaycastParams" then
											rp.CollisionGroup = orig.CollisionGroup
											rp.RespectCanCollide = orig.RespectCanCollide
											rp.IgnoreWater = orig.IgnoreWater
										end
										rp.FilterType = Enum.RaycastFilterType.Include
										rp.FilterDescendantsInstances = silent.chars
										args[3] = rp
										args.n = math.max(args.n, 3)
										silent.wallbanged = silent.wallbanged + 1
										wb_applied, changed = true, true
									end
								end
							else
								local r = args[1]
								if
									typeof(r) == "Ray"
									and r.Direction.Magnitude > 0
									and (r.Origin - cam.CFrame.Position).Magnitude <= CFG.silent.origin_radius
								then
									local did = false
									if redirect then
										args[1] = Ray.new(r.Origin, (pt - r.Origin).Unit * r.Direction.Magnitude)
										silent.redirected = silent.redirected + 1
										did, changed = true, true
									end
									-- only the whitelist variant can be turned into "characters only"
									if walls and m == "FindPartOnRayWithWhitelist" then
										local dir = args[1].Direction
										if did or (dir.Magnitude >= CFG.silent.wallbang_min_len and dir.Unit:Dot(look) > CFG.silent.wallbang_align) then
											args[2] = silent.chars
											silent.wallbanged = silent.wallbanged + 1
											changed = true
										end
									end
								end
							end
							if changed then
								if setnamecallmethod then
									setnamecallmethod(m)
								end
								if wb_applied then
									-- did the filtered ray reach a player through the wall on OUR side?
									local res = old(self, table.unpack(args, 1, args.n))
									if typeof(res) == "RaycastResult" then
										local inst = res.Instance
										for _, ch in ipairs(silent.chars) do
											if inst:IsDescendantOf(ch) then
												silent.wb_hits = silent.wb_hits + 1
												break
											end
										end
									end
									return res
								end
								return old(self, table.unpack(args, 1, args.n))
							end
						end
					end
				end
				return old(self, ...)
			end)
		)
	end)
	silent.hooked = ok and old ~= nil
	return silent.hooked
end

local R = {}
-- read-only scan of the game's own data (names, classes, module keys) -> file + console, so locked mods can be built from real paths
function R.run_scan(title, keywords, roots, file)
	local lines = { "# " .. title, "# game: " .. tostring(game.PlaceId), "" }
	local total = 0
	local classes = {
		ModuleScript = true,
		RemoteEvent = true,
		RemoteFunction = true,
		BindableEvent = true,
		StringValue = true,
		Folder = true,
		ScreenGui = true,
		Frame = true,
		TextLabel = true,
		ImageLabel = true,
	}
	for _, root in ipairs(roots) do
		if root then
			local n = 0
			for _, d in ipairs(root:GetDescendants()) do
				n = n + 1
				if n > 20000 then
					lines[#lines + 1] = "# (scan limit reached under " .. root.Name .. ")"
					break
				end
				if classes[d.ClassName] and not d:IsDescendantOf(gui) then
					local lname = string.lower(d.Name)
					for _, kw in ipairs(keywords) do
						if lname:find(kw, 1, true) then
							total = total + 1
							lines[#lines + 1] = d:GetFullName() .. " [" .. d.ClassName .. "]"
							if d:IsA("ModuleScript") and total <= 60 then
								local ok, res = pcall(require, d)
								if ok and type(res) == "table" then
									local keys, c = {}, 0
									for k, v in pairs(res) do
										c = c + 1
										if c > 40 then
											break
										end
										keys[#keys + 1] = tostring(k) .. ":" .. type(v)
									end
									table.sort(keys)
									lines[#lines + 1] = "    keys: " .. table.concat(keys, ", ")
								elseif ok then
									lines[#lines + 1] = "    returns " .. type(res)
								end
							end
							break
						end
					end
				end
			end
		end
	end
	lines[#lines + 1] = ""
	lines[#lines + 1] = "# matches: " .. total
	local text = table.concat(lines, "\n")
	print(text)
	local saved = false
	if writefile then
		pcall(function()
			if makefolder and not (isfolder and isfolder(CFG.config_folder)) then
				makefolder(CFG.config_folder)
			end
			writefile(file, text)
			saved = true
		end)
	end
	if setclipboard then
		pcall(setclipboard, text)
	end
	notify(total .. " matches" .. (saved and (" -> " .. file) or " (console only)"))
end

-- ===== Rivals research tools (read-only): deep module dump + data-remote logger =====
function R.resolve_path(root, path)
	local cur = root
	for seg in string.gmatch(path, "[^%.]+") do
		cur = cur and cur:FindFirstChild(seg)
	end
	return cur
end

function R.dump_table(t, depth, lines, ind, seen, budget)
	local keys = {}
	for k in pairs(t) do
		keys[#keys + 1] = k
	end
	table.sort(keys, function(x, y)
		return tostring(x) < tostring(y)
	end)
	for i, k in ipairs(keys) do
		if budget.n > 900 then
			return
		end
		if i > 80 then
			lines[#lines + 1] = ind .. "... (" .. (#keys - 80) .. " more keys)"
			return
		end
		budget.n = budget.n + 1
		local v = t[k]
		local tv = typeof(v)
		if tv == "table" and not seen[v] and depth < 3 then
			seen[v] = true
			lines[#lines + 1] = ind .. tostring(k) .. ": table"
			R.dump_table(v, depth + 1, lines, ind .. "  ", seen, budget)
		elseif tv == "string" or tv == "number" or tv == "boolean" then
			lines[#lines + 1] = ind .. tostring(k) .. ": " .. tv .. " = " .. string.sub(tostring(v), 1, 80)
		elseif tv == "function" then
			local info = ""
			if debug and debug.info then
				local ok, n, va = pcall(debug.info, v, "a")
				if ok and n ~= nil then
					info = " (params=" .. tostring(n) .. (va and ", vararg" or "") .. ")"
				end
			end
			lines[#lines + 1] = ind .. tostring(k) .. ": function" .. info
		else
			lines[#lines + 1] = ind .. tostring(k) .. ": " .. tv
		end
	end
end

function R.write_report(file, text)
	print(text)
	local saved = false
	if writefile then
		pcall(function()
			if makefolder and not (isfolder and isfolder(CFG.config_folder)) then
				makefolder(CFG.config_folder)
			end
			writefile(file, text)
			saved = true
		end)
	end
	if setclipboard then
		pcall(setclipboard, text)
	end
	return saved
end

function R.run_dump()
	local roots = { RS = ReplicatedStorage, PS = lp:FindFirstChild("PlayerScripts") }
	local lines = { "# Rivals deep dump (paths from scan_rivals.txt)", "# game: " .. tostring(game.PlaceId), "" }
	for _, t in ipairs(CFG.rivals.dump_targets) do
		local inst = roots[t.root] and R.resolve_path(roots[t.root], t.path)
		lines[#lines + 1] = "== " .. t.root .. "." .. t.path .. (inst and (" [" .. inst.ClassName .. "]") or " [NOT FOUND]")
		if inst and inst:IsA("ModuleScript") then
			local ok, res = pcall(require, inst)
			if not ok then
				lines[#lines + 1] = "  require failed: " .. tostring(res)
			elseif type(res) == "table" then
				R.dump_table(res, 0, lines, "  ", { [res] = true }, { n = 0 })
			else
				lines[#lines + 1] = "  returns " .. typeof(res)
			end
		end
		lines[#lines + 1] = ""
	end
	local text = table.concat(lines, "\n")
	notify("Dump " .. (R.write_report("Flizer/dump_rivals.txt", text) and "-> Flizer/dump_rivals.txt" or "(console only)"))
end

-- Unlock All Skins (client-side): replaces the library's Owns* checks so the game's own UI treats every cosmetic as owned.
-- Effect on equipping is decided by the server; callers that cached the function before this ran are not affected.
local unlock = { lib = nil, orig = {}, hooked = {} }
function R.unlock_apply(v)
	if v then
		local inst = R.resolve_path(ReplicatedStorage, CFG.rivals.cosmetic_lib)
		if not inst or not inst:IsA("ModuleScript") then
			return false, "CosmeticLibrary not found"
		end
		local ok, lib = pcall(require, inst)
		if not ok or type(lib) ~= "table" then
			return false, "require failed"
		end
		if setreadonly then
			pcall(setreadonly, lib, false)
		end
		local n = 0
		local always_true = function()
			return true
		end
		for _, name in ipairs(CFG.rivals.owns_funcs) do
			local f = lib[name]
			if type(f) == "function" and unlock.orig[name] == nil and unlock.hooked[name] == nil then
				local replaced = pcall(function()
					lib[name] = always_true
				end) and lib[name] == always_true
				if replaced then
					unlock.orig[name] = f
					n = n + 1
				elseif hookfunction then
					local ok2, oldf = pcall(hookfunction, f, always_true)
					if ok2 and oldf then
						unlock.hooked[name] = { f = f, old = oldf }
						n = n + 1
					end
				end
			end
		end
		unlock.lib = lib
		if n == 0 then
			return false, "no Owns* function could be replaced"
		end
		return true
	end
	for name, f in pairs(unlock.orig) do
		pcall(function()
			unlock.lib[name] = f
		end)
	end
	unlock.orig = {}
	for name, h in pairs(unlock.hooked) do
		if hookfunction then
			pcall(hookfunction, h.f, h.old)
		end
		unlock.hooked[name] = nil
	end
	return true
end

local spy = { hooked = false, lines = {} }
function R.ser(v, d)
	local t = typeof(v)
	if t == "string" then
		return string.format("%q", string.sub(v, 1, 60))
	elseif t == "number" or t == "boolean" or t == "nil" then
		return tostring(v)
	elseif t == "Instance" then
		return "<" .. v.ClassName .. ":" .. v.Name .. ">"
	elseif t == "table" then
		if d >= 2 then
			return "{...}"
		end
		local parts, n = {}, 0
		for k, x in pairs(v) do
			n = n + 1
			if n > 12 then
				parts[#parts + 1] = "..."
				break
			end
			parts[#parts + 1] = "[" .. R.ser(k, d + 1) .. "]=" .. R.ser(x, d + 1)
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return "<" .. t .. ">"
end

function R.spy_install()
	if spy.hooked then
		return true
	end
	if not silent_supported then
		return false
	end
	local data_root = R.resolve_path(ReplicatedStorage, CFG.rivals.data_remotes)
	if not data_root then
		return false
	end
	local wrap = newcclosure or function(f)
		return f
	end
	local old
	local ok = pcall(function()
		old = hookmetamethod(
			game,
			"__namecall",
			wrap(function(self, ...)
				if S.alive and ON.remotelog and not checkcaller() then
					local m = getnamecallmethod()
					if m == "FireServer" or m == "InvokeServer" then
						local p = self.Parent
						for _ = 1, 8 do
							if p == data_root or p == nil then
								break
							end
							p = p.Parent
						end
						if p == data_root then
							local args = table.pack(...)
							local parts = {}
							for i = 1, args.n do
								parts[i] = R.ser(args[i], 0)
							end
							spy.lines[#spy.lines + 1] = string.format("[%.1f] %s %s(%s)", os.clock(), m, self.Name, table.concat(parts, ", "))
							if #spy.lines > 300 then
								table.remove(spy.lines, 1)
							end
							pcall(R.write_report, "Flizer/remote_log_rivals.txt", table.concat(spy.lines, "\n"))
							if setnamecallmethod then
								setnamecallmethod(m)
							end
						end
					end
				end
				return old(self, ...)
			end)
		)
	end)
	spy.hooked = ok and old ~= nil
	return spy.hooked
end

-- ===== fire rate (heuristic, client-side) =====
-- Walks the game's loaded module tables for numeric fields named like a shot cooldown / fire rate and scales them.
-- The server may enforce its own cooldown; no Rivals weapon module path is known, so matching is by key name only.
local fr = { items = {}, index = setmetatable({}, { __mode = "k" }), last = 0 }

function fr.classify(key, path)
	if type(key) ~= "string" then
		return nil
	end
	local l = string.lower(key)
	local act = false
	for _, w in ipairs(CFG.firerate.actions) do
		if l:find(w, 1, true) then
			act = true
			break
		end
	end
	if act then
		for _, w in ipairs(CFG.firerate.time_words) do
			if l:find(w, 1, true) then
				return "time"
			end
		end
		for _, w in ipairs(CFG.firerate.rate_words) do
			if l:find(w, 1, true) then
				return "rate"
			end
		end
	end
	local bare = CFG.firerate.bare_keys[l]
	if bare then
		local lp_ = string.lower(path or "")
		for _, w in ipairs(CFG.firerate.path_words) do
			if lp_:find(w, 1, true) then
				return bare
			end
		end
	end
	return nil
end

function fr.walk(t, path, depth, seen, out, budget)
	if depth > 4 then
		return
	end
	for k, v in pairs(t) do
		budget.n = budget.n + 1
		if budget.n > CFG.firerate.max_nodes then
			return
		end
		local tv = type(v)
		if tv == "number" and v > 0 then
			local kind = fr.classify(k, path)
			if kind then
				out[#out + 1] = { t = t, k = k, v = v, kind = kind, path = path .. "." .. tostring(k) }
			end
		elseif tv == "table" and not seen[v] then
			seen[v] = true
			fr.walk(v, path .. "." .. tostring(k), depth + 1, seen, out, budget)
		end
	end
end

function fr.scan()
	local list = {}
	local ok, mods = false, nil
	if getloadedmodules then
		ok, mods = pcall(getloadedmodules)
	end
	if ok and type(mods) == "table" then
		list = mods
	else
		for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
			if d:IsA("ModuleScript") then
				list[#list + 1] = d
			end
		end
	end
	local out, budget = {}, { n = 0 }
	local stats = { listed = #list, required = 0, api = getloadedmodules ~= nil }
	for i, m in ipairs(list) do
		if i > CFG.firerate.max_modules or budget.n > CFG.firerate.max_nodes then
			break
		end
		local full = string.lower(m:GetFullName())
		local skip = false
		for _, w in ipairs(CFG.firerate.skip_paths) do
			if full:find(w, 1, true) then
				skip = true
				break
			end
		end
		if not skip then
			local rok, res = pcall(require, m)
			if rok and type(res) == "table" then
				stats.required = stats.required + 1
				pcall(fr.walk, res, m.Name, 0, { [res] = true }, out, budget)
			end
		end
	end
	stats.nodes = budget.n
	return out, stats
end

function fr.value(item)
	local mult = CFG.firerate.mult.val
	return item.kind == "time" and item.orig / mult or item.orig * mult
end

function fr.set(item)
	local v = fr.value(item)
	if setreadonly then
		pcall(setreadonly, item.t, false)
	end
	return pcall(function()
		item.t[item.k] = v
	end)
end

function fr.apply()
	for _, f in ipairs(fr.scan()) do
		local idx = fr.index[f.t]
		if not idx then
			idx = {}
			fr.index[f.t] = idx
		end
		if not idx[f.k] then
			idx[f.k] = true
			local item = { t = f.t, k = f.k, orig = f.v, kind = f.kind, path = f.path }
			if fr.set(item) then
				fr.items[#fr.items + 1] = item
			else
				idx[f.k] = nil
			end
		end
	end
	return #fr.items
end

function fr.reapply()
	for _, item in ipairs(fr.items) do
		fr.set(item)
	end
end

function fr.restore()
	for _, item in ipairs(fr.items) do
		pcall(function()
			item.t[item.k] = item.orig
		end)
		local idx = fr.index[item.t]
		if idx then
			idx[item.k] = nil
		end
	end
	fr.items = {}
end

function fr.report()
	local found, stats = fr.scan()
	local lines = {
		"# fire-rate field scan (heuristic key match)",
		"# game: " .. tostring(game.PlaceId),
		"# getloadedmodules: " .. tostring(stats.api) .. " | modules listed: " .. stats.listed .. " | tables read: " .. stats.required .. " | nodes: " .. stats.nodes,
		"",
	}
	for _, f in ipairs(found) do
		lines[#lines + 1] = f.path .. " = " .. tostring(f.v) .. "  (" .. f.kind .. ")"
	end
	lines[#lines + 1] = ""
	lines[#lines + 1] = "# matches: " .. #found
	local saved = R.write_report("Flizer/firerate_scan.txt", table.concat(lines, "\n"))
	notify(#found .. " fields" .. (saved and " -> Flizer/firerate_scan.txt" or " (console only)"))
end

-- ===== per-frame physics driver =====
local last_slow = 0
local weather_exact = nil
local lbl_disaster, lbl_silent, lbl_aimdbg = nil, nil, nil
local function weather_match(name)
	if weather_exact and weather_exact[name] then
		return true
	end
	local l = string.lower(name)
	for _, kw in ipairs(CFG.nds.weather_keywords or {}) do
		if l:find(kw, 1, true) then
			return true
		end
	end
	return false
end
track(RunService.Heartbeat:Connect(function()
	if not S.alive then
		return
	end
	local char, hum, root = get_parts()
	if root then
		if ON.speed then
			hum.WalkSpeed = CFG.walk.val
		end
		if ON.spin then
			spin_step(root)
		end
		if ON.fly then
			fly_step(hum, root)
		elseif ON.float then
			float_step(root)
		end
		if ON.freeze then
			root.Anchored = true
			root.AssemblyLinearVelocity = Vector3.zero
		end
		if ON.rgb then
			rgb_step(char)
		end
		if ON.bighead then
			bighead_step(char, hum)
		end
		if ON.sparkle then
			ensure_child(root, "Sparkles", "FlizerSparkles")
		end
		if ON.fire then
			ensure_child(root, "Fire", "FlizerFire")
		end
		if ON.nofall then
			nofall_step(root)
		end
	end
	if os.clock() - last_slow > 1 then
		last_slow = os.clock()
		fov_circle.Visible = (ON.aimbot or ON.silentaim) == true
		if cur_game == "rivals" then
			if lbl_silent then
				lbl_silent.Text = "Silent: seen " .. silent.seen .. " | redirected " .. silent.redirected .. " | wallbang " .. silent.wallbanged .. " | client hit " .. silent.wb_hits
			end
			local st = AIM.stats
			if lbl_aimdbg and st.players then
				lbl_aimdbg.Text = string.format(
					"Aim debug: players %d | no char %d | dead %d | team %d | no part %d | behind %d | out of FOV %d | wall %d",
					st.players, st.nochar, st.dead, st.team, st.nopart, st.behind, st.fov, st.wall
				)
			end
		end
		if cur_game == "nds" and lbl_disaster then
			lbl_disaster.Text = "Current Disaster: " .. (read_disaster() or "not detected")
		end
		if ON.firerate and os.clock() - fr.last > CFG.firerate.rescan_s then
			fr.last = os.clock()
			fr.apply()
		end
		if ON.noweather then
			local pg = lp:FindFirstChildOfClass("PlayerGui")
			if pg then
				for _, d in ipairs(pg:GetDescendants()) do
					if weather_match(d.Name) and not d:IsDescendantOf(gui) then
						if d:IsA("ScreenGui") then
							d.Enabled = false
						elseif d:IsA("GuiObject") then
							d.Visible = false
						end
					end
				end
			end
		end
	end
end))

track(UserInputService.JumpRequest:Connect(function()
	if not (ON.infjump and S.alive) or ON.fly then
		return
	end
	local _, hum = get_parts()
	if hum then
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
	end
end))

-- ===== auto execute =====
local function autoexec_loader()
	return table.concat({
		"-- Flizer autoexec loader (written by Flizer)",
		"if not game:IsLoaded() then game.Loaded:Wait() end",
		'local ok, src = pcall(readfile, "' .. CFG.config_folder .. '/flizer.lua")',
		'if ok and type(src) == "string" and #src > 1000 then',
		"\t(getgenv and getgenv() or _G).FlizerAutoexec = true",
		"\tlocal fn = loadstring(src)",
		"\tif fn then fn() end",
		"end",
	}, "\n")
end

local function autoexec_apply(v)
	if not writefile then
		notify("Auto Execute: executor has no file API")
		return false
	end
	local script_path = CFG.config_folder .. "/flizer.lua"
	if v then
		local src = type(env.FlizerSource) == "string" and env.FlizerSource or nil
		if not src and isfile and isfile(script_path) then
			local ok, s2 = pcall(readfile, script_path)
			src = ok and s2 or nil
		end
		if not src or #src < 1000 then
			notify("Auto Execute: run the Flizer launcher file once")
			return false
		end
		pcall(function()
			if makefolder and not (isfolder and isfolder(CFG.config_folder)) then
				makefolder(CFG.config_folder)
			end
		end)
		if not pcall(writefile, script_path, src) then
			notify("Auto Execute: could not save the script")
			return false
		end
		local loader, wrote = autoexec_loader(), {}
		for _, path in ipairs(CFG.autoexec_paths) do
			if pcall(writefile, path, loader) and (not isfile or isfile(path)) then
				wrote[#wrote + 1] = path
			end
		end
		local queued = queue_on_teleport ~= nil and pcall(queue_on_teleport, loader)
		if #wrote == 0 and not queued then
			notify("Auto Execute: no writable autoexec folder found")
			return false
		end
		print("[Flizer] autoexec loader written to: " .. (#wrote > 0 and table.concat(wrote, ", ") or "(none)") .. " | teleport queue: " .. tostring(queued))
		notify("Auto Execute on (" .. #wrote .. " file, queue " .. (queued and "yes" or "no") .. ")")
		return true
	end
	local loader = autoexec_loader()
	for _, path in ipairs(CFG.autoexec_paths) do
		if isfile and isfile(path) and delfile then
			local ok, cur = pcall(readfile, path)
			if ok and cur == loader then
				pcall(delfile, path)
			end
		end
	end
	notify("Auto Execute off")
	return true
end

-- ===== SETTINGS page =====
stage(0.3, "Building settings")
add_section(pages.Settings, "Menu color")
build_picker(pages.Settings, pages.Settings)
add_toggle(pages.Settings, "gradient", "Menu Gradient", {
	setting = true,
	on_change = function(v)
		UI.gradient = v
		apply_theme()
	end,
})

local function collect_config()
	local data = { color = { UI.h, UI.s, UI.v }, scale = CFG.scale.val, aim_part = AIM.part, steppers = {}, toggles = {} }
	for k, st in pairs(steppers) do
		data.steppers[k] = st.c.val
	end
	for k, m in pairs(Mods) do
		if not m.gated then
			data.toggles[k] = ON[k] == true
		end
	end
	return data
end

local function save_config()
	if not (writefile and makefolder) then
		notify("Executor has no file API")
		return
	end
	pcall(function()
		if isfolder and not isfolder(CFG.config_folder) then
			makefolder(CFG.config_folder)
		elseif not isfolder then
			makefolder(CFG.config_folder)
		end
	end)
	local ok, err = pcall(function()
		writefile(CFG.config_file, HttpService:JSONEncode(collect_config()))
	end)
	notify(ok and "Config saved" or "Save failed")
	if not ok then
		warnf("save", err)
	end
end

local aim_part_refresh = nil
local function load_config()
	if not (readfile and isfile) then
		notify("Executor has no file API")
		return
	end
	if not isfile(CFG.config_file) then
		notify("No saved config")
		return
	end
	local ok, data = pcall(function()
		return HttpService:JSONDecode(readfile(CFG.config_file))
	end)
	if not ok or type(data) ~= "table" then
		notify("Config unreadable")
		return
	end
	local c = data.color
	if type(c) == "table" and type(c[1]) == "number" and type(c[2]) == "number" and type(c[3]) == "number" then
		UI.h = math.clamp(c[1], 0, 0.999)
		UI.s = math.clamp(c[2], 0, 1)
		UI.v = math.clamp(c[3], 0, 1)
		apply_theme()
		picker_refresh()
	end
	if type(data.steppers) == "table" then
		for k, v in pairs(data.steppers) do
			local st = steppers[k]
			if st and type(v) == "number" and v == v then
				st.c.val = math.clamp(v, st.c.min, st.c.max)
				st.refresh()
				if st.on_change then
					st.on_change(st.c.val)
				end
			end
		end
	end
	if CFG.aim.parts[data.aim_part] then
		AIM.part = data.aim_part
		if aim_part_refresh then
			aim_part_refresh()
		end
	end
	if type(data.toggles) == "table" then
		for k, v in pairs(data.toggles) do
			if Mods[k] and not Mods[k].gated and type(v) == "boolean" then
				mod_set(k, v)
			end
		end
	end
	notify("Config loaded")
end

add_button(pages.Settings, "Save Config", T.panel2, save_config, false)
add_button(pages.Settings, "Load Config", T.panel2, load_config, false)
add_stepper(pages.Settings, "menu_scale", "Menu Scale", CFG.scale, function(x)
	return string.format("%d%%", math.floor(x * 100 + 0.5))
end, apply_scale)

add_toggle(pages.Settings, "autoexec", "Auto Execute", {
	setting = true,
	on_change = function(v)
		if not autoexec_apply(v) and v then
			mod_set("autoexec", false)
		end
	end,
})

local unload
add_button(pages.Settings, "Unload Flizer", T.danger, function()
	unload()
end, false)

-- ===== MOVEMENT page =====
stage(0.45, "Building movement")
add_section(pages.Movement, "Movement")
add_toggle(pages.Movement, "fly", "Fly", {
	on_change = function(v)
		fly.up, fly.down = false, false
		if not v then
			fly_stop()
		end
	end,
})
add_stepper(pages.Movement, "fly_speed", "Fly Speed", CFG.fly)
add_toggle(pages.Movement, "taptp", "Tap to TP")
add_section(pages.Movement, "Teleport to player")
local tp_sel = add_player_dropdown(pages.Movement)
add_button(pages.Movement, "Teleport", T.accent, function()
	teleport_to_player(tp_sel.player)
end, true)
add_toggle(pages.Movement, "float", "Float", {
	on_change = function(v)
		if not v then
			destroy_ref(float, "bv")
		end
	end,
})
add_toggle(pages.Movement, "freeze", "Freeze", {
	on_change = function(v)
		if not v then
			local _, _, root = get_parts()
			if root then
				root.Anchored = false
			end
		end
	end,
})
add_section(pages.Movement, "Speed / jump")
add_toggle(pages.Movement, "speed", "Speed", {
	on_change = function(v)
		if v then
			local _, hum = get_parts()
			if hum and not speed_orig then
				speed_orig = hum.WalkSpeed
			end
		else
			speed_restore()
			speed_orig = nil
		end
	end,
})
add_stepper(pages.Movement, "walk_speed", "Walk Speed", CFG.walk)
add_toggle(pages.Movement, "infjump", "Infinite Jump")
add_section(pages.Movement, "Fling")
add_toggle(pages.Movement, "walkfling", "Walkfling", {
	on_change = function(v)
		wf.run = v
		if v then
			walkfling_start()
		end
	end,
})
local fling_sel = add_player_dropdown(pages.Movement)
add_button(pages.Movement, "Fling selected player", T.accent, function()
	fling_run(fling_sel.player)
end, true)

-- ===== FUN page =====
stage(0.58, "Building fun")
add_section(pages.Fun, "Fun (local player only)")
add_toggle(pages.Fun, "rgb", "RGB Player", {
	on_change = function(v)
		if not v then
			rgb_restore()
		end
	end,
})
add_toggle(pages.Fun, "bighead", "BigHead Player", {
	on_change = function(v)
		if not v then
			bighead_restore()
		end
	end,
})
add_toggle(pages.Fun, "spin", "Spin", {
	on_change = function(v)
		if not v then
			destroy_ref(spin, "bav")
		end
	end,
})
add_stepper(pages.Fun, "spin_speed", "Spin Speed", CFG.spin)
add_toggle(pages.Fun, "dance", "Dance", {
	on_change = function(v)
		if v then
			if not dance_start() then
				notify("Dance unavailable (no Animate/PlayEmote)")
				mod_set("dance", false)
			end
		else
			dance_stop()
		end
	end,
})
add_toggle(pages.Fun, "sparkle", "Sparkle Player", {
	on_change = function(v)
		if not v then
			remove_child("FlizerSparkles")
		end
	end,
})
add_toggle(pages.Fun, "fire", "Fire Player", {
	on_change = function(v)
		if not v then
			remove_child("FlizerFire")
		end
	end,
})

-- ===== VISUAL page (ESP is the master switch for the rest) =====
add_section(pages.Visual, "Visual")
add_toggle(pages.Visual, "esp", "ESP (master)")
add_toggle(pages.Visual, "tracers", "Tracers")
add_toggle(pages.Visual, "chams", "Chams")
add_toggle(pages.Visual, "box", "Box ESP")
add_toggle(pages.Visual, "nameesp", "Name ESP")
add_toggle(pages.Visual, "rainbow", "Rainbow Color ESP")

-- ===== GAME page =====
stage(0.7, "Building game mods")
add_section(pages.Game, "Game mods")
local game_msg = add_text(pages.Game, "No supported game detected. See Info tab for the supported list.", T.dim)
local grp_rivals = make_group(pages.Game)
grp_rivals.Visible = false
local grp_nds = make_group(pages.Game)
grp_nds.Visible = false

add_section(grp_rivals, "Rivals")
if silent_supported then
	add_toggle(grp_rivals, "silentaim", "Silent Aim", {
		game = "rivals",
		on_change = function(v)
			if v and not silent_install() then
				notify("Silent Aim: hook install failed")
				mod_set("silentaim", false)
			end
		end,
	})
else
	add_toggle(grp_rivals, "silentaim", "Silent Aim", {
		game = "rivals",
		gated = "Silent Aim: this executor lacks hookmetamethod/getnamecallmethod/checkcaller",
	})
end
lbl_silent = add_text(grp_rivals, "Silent: raycasts seen 0 | redirected 0", T.dim)
add_stepper(grp_rivals, "silent_hit", "Silent Hit Chance", CFG.silent.hit, function(x)
	return x .. "%"
end)
if silent_supported then
	add_toggle(grp_rivals, "wallbang", "Wall Bang (shots ignore walls)", {
		game = "rivals",
		on_change = function(v)
			if v and not silent_install() then
				notify("Wall Bang: hook install failed")
				mod_set("wallbang", false)
			end
		end,
	})
else
	add_toggle(grp_rivals, "wallbang", "Wall Bang", {
		game = "rivals",
		gated = "Wall Bang: this executor lacks hookmetamethod/getnamecallmethod/checkcaller",
	})
end
add_toggle(grp_rivals, "aimbot", "Aimbot", { game = "rivals" })
local btn_part = add_button(grp_rivals, "Aim Part: Head", T.panel2, function()
	AIM.part = (AIM.part == "Head") and "Body" or "Head"
	aim_part_refresh()
end, false)
aim_part_refresh = function()
	btn_part.Text = "Aim Part: " .. AIM.part
end
add_stepper(grp_rivals, "aim_smooth", "Aim Smoothness (1 = instant)", CFG.aim.smooth)
add_stepper(grp_rivals, "aim_reaction", "Reaction Time", CFG.aim.reaction, function(x)
	return x .. " ms"
end)
add_stepper(grp_rivals, "aim_fov", "Aim FOV (px)", CFG.aim.fov, nil, function(v)
	fov_circle.Size = UDim2.fromOffset(v * 2, v * 2)
end)
add_stepper(grp_rivals, "aim_predict", "Aim Prediction (lead)", CFG.aim.predict, function(x)
	return x .. " ms"
end)
add_toggle(grp_rivals, "humanize", "Humanize (less blatant)", { setting = true })
add_stepper(grp_rivals, "aim_turn", "Max Turn Speed (Humanize)", CFG.aim.turn, function(x)
	return x .. " d/s"
end)
add_toggle(grp_rivals, "holdaim", "Aim only while RMB held (PC)", { setting = true })
add_toggle(grp_rivals, "teamcheck", "Team Check", { setting = true, default = true })
add_toggle(grp_rivals, "wallcheck", "Wall Check", { setting = true, default = true })
lbl_aimdbg = add_text(grp_rivals, "Aim debug: enable Aimbot or Silent Aim", T.dim)
lbl_aimdbg.TextSize = 12
lbl_aimdbg.Size = UDim2.new(1, -6, 0, 34)
add_section(grp_rivals, "Weapon (client-side)")
add_toggle(grp_rivals, "firerate", "Fire Rate", {
	game = "rivals",
	on_change = function(v)
		if v then
			fr.last = os.clock()
			local n = fr.apply()
			notify(n > 0 and (n .. " fire-rate fields patched") or "No fire-rate fields found - run the scan")
		else
			fr.restore()
		end
	end,
})
add_stepper(grp_rivals, "firerate_mult", "Fire Rate Multiplier", CFG.firerate.mult, function(x)
	return x .. "x"
end, function()
	if ON.firerate then
		fr.reapply()
	end
end)
if CFG.firerate.show_scan then
	add_button(grp_rivals, "Scan fire-rate fields", T.panel2, fr.report, false)
end
add_toggle(grp_rivals, "unlockskins", "Unlock All Skins (UI only)", {
	game = "rivals",
	on_change = function(v)
		local ok, why = R.unlock_apply(v)
		if v and not ok then
			notify("Unlock: " .. tostring(why))
			mod_set("unlockskins", false)
		elseif v then
			notify("Owns* checks replaced - open the Equipment page")
		end
	end,
})
add_toggle(grp_rivals, "esp", "ESP", { game = "rivals" })
if CFG.research_ui then
	add_section(grp_rivals, "Research (read-only)")
	add_button(grp_rivals, "Deep dump skin modules", T.panel2, R.run_dump, false)
	if silent_supported then
		add_toggle(grp_rivals, "remotelog", "Log Data Remotes (equip a skin)", {
			setting = true,
			on_change = function(v)
				if v and not R.spy_install() then
					notify("Remote log: hook failed or Remotes.Data not found")
					mod_set("remotelog", false)
				elseif v then
					notify("Logging -> Flizer/remote_log_rivals.txt")
				end
			end,
		})
	end
	add_button(grp_rivals, "Scan skins/inventory", T.panel2, function()
		R.run_scan(
			"Rivals skin/inventory scan",
			{ "skin", "cosmetic", "inventory", "loadout", "wrap", "unlock", "owned", "equip", "weapon" },
			{ ReplicatedStorage, lp },
			"Flizer/scan_rivals.txt"
		)
	end, false)
end

add_section(grp_nds, "Natural Disaster Survival")
add_toggle(grp_nds, "nofall", "No Fall Damage", { game = "nds" })
lbl_disaster = add_text(grp_nds, "Current Disaster: not detected", T.text)
if type(CFG.nds.weather_ui_names) == "table" then
	weather_exact = {}
	for _, n in ipairs(CFG.nds.weather_ui_names) do
		weather_exact[n] = true
	end
end
add_toggle(grp_nds, "noweather", "No Weather UI", {
	game = "nds",
	on_change = function(v)
		if v then
			local pg = lp:FindFirstChildOfClass("PlayerGui")
			local hit = false
			if pg then
				for _, d in ipairs(pg:GetDescendants()) do
					if weather_match(d.Name) and not d:IsDescendantOf(gui) then
						hit = true
						break
					end
				end
			end
			if not hit then
				notify("No GUI matched 'weather' - use the scan button")
			end
		else
			local pg = lp:FindFirstChildOfClass("PlayerGui")
			if pg then
				for _, d in ipairs(pg:GetDescendants()) do
					if weather_match(d.Name) and not d:IsDescendantOf(gui) then
						if d:IsA("ScreenGui") then
							d.Enabled = true
						elseif d:IsA("GuiObject") then
							d.Visible = true
						end
					end
				end
			end
		end
	end,
})
if CFG.research_ui then
	add_button(grp_nds, "Scan weather/disaster UI (read-only)", T.panel2, function()
		R.run_scan(
			"NDS weather/disaster UI scan",
			{ "weather", "disaster", "storm", "rain", "status", "timer" },
			{ lp:FindFirstChildOfClass("PlayerGui"), ReplicatedStorage },
			"Flizer/scan_nds.txt"
		)
	end, false)
end

-- ===== INFO page =====
stage(0.82, "Building info")
local function get_executor()
	if identifyexecutor then
		local ok, n, v = pcall(identifyexecutor)
		if ok and n then
			return tostring(n) .. (v and (" " .. tostring(v)) or "")
		end
	end
	return "Unknown"
end
add_section(pages.Info, "Info")
add_text(pages.Info, "Current Executor: " .. get_executor())
add_text(pages.Info, "Roblox Username: " .. lp.Name .. " (" .. lp.DisplayName .. ")")
local avatar = new("ImageLabel", {
	Size = UDim2.fromOffset(96, 96),
	BackgroundColor3 = T.panel,
	LayoutOrder = next_order(pages.Info),
	Image = "",
	Parent = pages.Info,
}, { corner(10) })
local lbl_enabled = add_text(pages.Info, "Mods Enabled: 0")
local lbl_total = add_text(pages.Info, "Mods in Menu: 0")
local lbl_game = add_text(pages.Info, "Detected game: none", T.dim)
do
	local names = {}
	for _, g in ipairs(CFG.games) do
		names[#names + 1] = g.label
	end
	add_text(pages.Info, "Supported games: " .. table.concat(names, ", "), T.dim)
end

update_counts = function()
	local en, tot, locked = 0, 0, 0
	for k, m in pairs(Mods) do
		if not m.setting and (m.game == nil or m.game == cur_game) then
			if m.gated then
				locked = locked + 1
			else
				tot = tot + 1
				if ON[k] then
					en = en + 1
				end
			end
		end
	end
	lbl_enabled.Text = "Mods Enabled: " .. en
	lbl_total.Text = "Mods in Menu: " .. tot .. (locked > 0 and (" (+" .. locked .. " locked)") or "")
end

-- ===== CREDITS page =====
add_section(pages.Credits, "Credits")
for _, name in ipairs(CFG.credits) do
	local card = new("Frame", {
		Size = UDim2.new(1, -6, 0, 38),
		BackgroundColor3 = T.panel,
		LayoutOrder = next_order(pages.Credits),
		Parent = pages.Credits,
	}, { corner(8) })
	local bar_c = new("Frame", {
		Size = UDim2.new(0, 3, 0.6, 0),
		Position = UDim2.new(0, 8, 0.2, 0),
		BorderSizePixel = 0,
		Parent = card,
	}, { corner(2) })
	bind_accent(bar_c, "BackgroundColor3")
	new("TextLabel", {
		Size = UDim2.new(1, -30, 1, 0),
		Position = UDim2.fromOffset(22, 0),
		BackgroundTransparency = 1,
		Text = name,
		TextColor3 = T.text,
		Font = Enum.Font.GothamBold,
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = card,
	})
end

-- ===== overlays: fly pad, toast, floating button =====
local pad = new("Frame", {
	Size = UDim2.fromOffset(58, 124),
	Position = UDim2.new(1, -80, 0.5, -62),
	BackgroundTransparency = 1,
	Visible = false,
	Parent = gui,
})
local function pad_button(text, y, key)
	local b = new("TextButton", {
		Size = UDim2.fromOffset(58, 58),
		Position = UDim2.fromOffset(0, y),
		BackgroundColor3 = T.panel,
		BackgroundTransparency = 0.15,
		Text = text,
		TextColor3 = T.text,
		Font = Enum.Font.GothamBold,
		TextSize = 22,
		AutoButtonColor = false,
		Parent = pad,
	}, { corner(29), stroke(T.accent, 1.5) })
	b.InputBegan:Connect(function(i)
		if is_pointer(i) then
			fly[key] = true
		end
	end)
	b.InputEnded:Connect(function(i)
		if is_pointer(i) then
			fly[key] = false
		end
	end)
end
pad_button("^", 0, "up")
pad_button("v", 66, "down")
track(RunService.Heartbeat:Connect(function()
	local want = ON.fly == true
	if pad.Visible ~= want then
		pad.Visible = want
		if not want then
			fly.up, fly.down = false, false
		end
	end
end))

toast = new("TextLabel", {
	AnchorPoint = Vector2.new(0.5, 1),
	Size = UDim2.fromOffset(280, 30),
	Position = UDim2.new(0.5, 0, 1, -30),
	BackgroundColor3 = T.panel,
	Text = "",
	TextColor3 = T.text,
	Font = Enum.Font.GothamMedium,
	TextSize = 13,
	Visible = false,
	ZIndex = 50,
	Parent = gui,
}, { corner(8), stroke(T.accent, 1) })

local fab = new("TextButton", {
	Size = UDim2.fromOffset(50, 50),
	Position = UDim2.fromOffset(20, 16),
	BackgroundColor3 = T.accent,
	Text = "F",
	TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.GothamBlack,
	TextSize = 22,
	AutoButtonColor = false,
	Visible = false,
	ZIndex = 10,
	Parent = gui,
}, { corner(25), stroke(Color3.new(1, 1, 1), 1.5) })
bind_grad(fab, "BackgroundColor3", nil)
bind_accent(load_fill, "BackgroundColor3")

make_draggable(fab, fab, function()
	show_window(not window_open)
end)
make_draggable(bar, window, nil)
btn_min.Activated:Connect(function()
	set_minimized(not minimized)
end)
btn_close.Activated:Connect(function()
	show_window(false)
end)

track(UserInputService.InputBegan:Connect(function(i, gp)
	if gp or i.UserInputType ~= Enum.UserInputType.Keyboard then
		return
	end
	if i.KeyCode == CFG.toggle_key then
		show_window(not window_open)
	elseif i.KeyCode == CFG.fly_up_key then
		fly.up = true
	elseif i.KeyCode == CFG.fly_down_key then
		fly.down = true
	end
end))
track(UserInputService.InputEnded:Connect(function(i)
	if i.UserInputType ~= Enum.UserInputType.Keyboard then
		return
	end
	if i.KeyCode == CFG.fly_up_key then
		fly.up = false
	elseif i.KeyCode == CFG.fly_down_key then
		fly.down = false
	end
end))

-- ===== game detection / avatar =====
local function set_game(key, how)
	cur_game = key
	grp_rivals.Visible = key == "rivals"
	grp_nds.Visible = key == "nds"
	game_msg.Visible = key == nil
	local label = "none"
	for _, g in ipairs(CFG.games) do
		if g.key == key then
			label = g.label
		end
	end
	lbl_game.Text = "Detected game: " .. label .. (how and (" (" .. how .. ")") or "")
	update_counts()
end

-- Detection survives duels / subplaces: exact place id, then instances every place of the game shares,
-- then the universe id remembered from an earlier detection (game.GameId is shared by all places of an experience), then the place name.
local GAMES_FILE = CFG.config_folder .. "/games.json"
local function games_cache_load()
	if not (readfile and isfile) then
		return {}
	end
	local ok, d = pcall(function()
		if isfile(GAMES_FILE) then
			return HttpService:JSONDecode(readfile(GAMES_FILE))
		end
		return nil
	end)
	return (ok and type(d) == "table") and d or {}
end

local function games_cache_save(c)
	if not writefile then
		return
	end
	pcall(function()
		if makefolder and not (isfolder and isfolder(CFG.config_folder)) then
			makefolder(CFG.config_folder)
		end
		writefile(GAMES_FILE, HttpService:JSONEncode(c))
	end)
end

local function detect_game()
	local uid = tostring(game.GameId)
	local cache = games_cache_load()
	local function found(key, how)
		if uid ~= "0" and cache[uid] ~= key then
			cache[uid] = key
			games_cache_save(cache)
		end
		return key, how
	end
	for _, g in ipairs(CFG.games) do
		if g.place_id ~= nil and g.place_id == game.PlaceId then
			return found(g.key, "place id")
		end
	end
	for _, g in ipairs(CFG.games) do
		if g.fingerprint then
			local all = true
			for _, path in ipairs(g.fingerprint) do
				if not R.resolve_path(ReplicatedStorage, path) then
					all = false
					break
				end
			end
			if all then
				return found(g.key, "fingerprint")
			end
		end
	end
	local ck = cache[uid]
	if ck then
		for _, g in ipairs(CFG.games) do
			if g.key == ck then
				return ck, "universe cache"
			end
		end
	end
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfo(game.PlaceId)
	end)
	if ok and type(info) == "table" and type(info.Name) == "string" then
		local name = string.lower(info.Name)
		for _, g in ipairs(CFG.games) do
			if g.match and name:find(g.match, 1, true) then
				return found(g.key, "place name")
			end
		end
	end
	return nil
end

apply_theme()
apply_scale()
update_counts()
select_tab("Settings")

stage(0.9, "Detecting game")
do
	local done, late, key, how = false, false, nil, nil
	task.spawn(function()
		key, how = detect_game()
		done = true
		if late and S.alive then
			set_game(key, how)
		end
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < 3 do
		task.wait(0.05)
	end
	if done then
		set_game(key, how)
	else
		late = true
	end
	-- instances can replicate late and name lookups can fail: keep retrying for ~60 s while nothing was detected
	task.spawn(function()
		for _ = 1, 20 do
			task.wait(3)
			if not S.alive or cur_game then
				return
			end
			local k, h = detect_game()
			if k then
				set_game(k, h)
				return
			end
		end
	end)
end

stage(0.96, "Loading avatar")
do
	local done = false
	task.spawn(function()
		local ok, img = pcall(function()
			return Players:GetUserThumbnailAsync(lp.UserId, Enum.ThumbnailType.AvatarBust, Enum.ThumbnailSize.Size180x180)
		end)
		if ok and S.alive then
			avatar.Image = img
		end
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < 2 do
		task.wait(0.05)
	end
end

stage(1, "Ready")
tween(loading, 0.4, { GroupTransparency = 1 })
task.delay(0.45, function()
	load_conn:Disconnect()
	loading:Destroy()
end)
fab.Visible = true
show_window(true)
if env.FlizerAutoexec then
	env.FlizerAutoexec = nil
	task.spawn(load_config)
end

-- ===== unload =====
unload = function()
	if not S.alive then
		return
	end
	S.alive = false
	wf.run = false
	pcall(function()
		RunService:UnbindFromRenderStep(AIM_BIND)
	end)
	for _, o in pairs(esp_objs) do
		esp_destroy(o)
	end
	fly_stop()
	destroy_ref(float, "bv")
	destroy_ref(spin, "bav")
	rgb_restore()
	bighead_restore()
	pcall(R.unlock_apply, false)
	pcall(fr.restore)
	remove_child("FlizerSparkles")
	remove_child("FlizerFire")
	if ON.dance then
		dance_stop()
	end
	if ON.speed then
		speed_restore()
	end
	local _, _, root = get_parts()
	if root and ON.freeze then
		root.Anchored = false
	end
	for _, c in ipairs(conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	pcall(function()
		load_conn:Disconnect()
	end)
	esp_folder:Destroy()
	gui:Destroy()
	if env.Flizer and env.Flizer.unload == unload then
		env.Flizer = nil
	end
end

env.Flizer = { unload = unload }
notify("Flizer loaded")
]==]
env.FlizerSource = SRC
local fn, err = loadstring(SRC, "=Flizer")
if not fn then
	warn("[Flizer] failed to compile:", err)
	return
end
fn()
