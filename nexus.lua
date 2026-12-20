-- Luau | Roblox client-side script | Delta executor (Android / iOS / PC) | Flizer v1.0
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")

local lp = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G

if env.Flizer then
	pcall(env.Flizer.unload)
end

-- ===== config (all tunables live here; fling/walkfling magnitudes are UNCALIBRATED community-style values) =====
local CFG = {
	title = "Flizer",
	toggle_key = Enum.KeyCode.RightShift,
	fly_up_key = Enum.KeyCode.E,
	fly_down_key = Enum.KeyCode.Q,
	fly = { speed = 60, min = 10, max = 300, step = 10 },
	walk = { speed = 50, min = 16, max = 300, step = 10 },
	spin = { speed = 20, min = 5, max = 200, step = 5 },
	walkfling_mult = 10000,
	fling_time = 3,
	fling_done_speed = 300,
	fling_lin = Vector3.new(9e7, 9e8, 9e7),
	fling_ang = Vector3.new(9e8, 9e8, 9e8),
	drag_threshold = 6,
}

local T = {
	bg = Color3.fromRGB(16, 16, 22),
	panel = Color3.fromRGB(28, 28, 38),
	panel2 = Color3.fromRGB(38, 38, 52),
	accent = Color3.fromRGB(150, 105, 255),
	text = Color3.fromRGB(235, 235, 245),
	dim = Color3.fromRGB(150, 150, 170),
	off = Color3.fromRGB(70, 70, 88),
	danger = Color3.fromRGB(235, 80, 100),
}

-- ===== state =====
local S = { alive = true, toast_id = 0 }
local conns = {}
local function track(c)
	conns[#conns + 1] = c
	return c
end

local fly = { on = false, up = false, down = false, bv = nil, bg = nil }
local speed = { on = false, original = nil }
local spin = { on = false, bav = nil }
local jump = { on = false }
local wf = { on = false }
local fling = { target = nil, busy = false }

local toast

local function notify(msg)
	if not toast then
		return
	end
	S.toast_id = S.toast_id + 1
	local id = S.toast_id
	toast.Text = msg
	toast.Visible = true
	task.delay(2, function()
		if S.toast_id == id and toast then
			toast.Visible = false
		end
	end)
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

-- ===== features =====
local function fly_clear_movers()
	if fly.bv then
		fly.bv:Destroy()
		fly.bv = nil
	end
	if fly.bg then
		fly.bg:Destroy()
		fly.bg = nil
	end
end

local function fly_stop()
	fly_clear_movers()
	local _, hum = get_parts()
	if hum then
		hum.PlatformStand = false
	end
end

-- direction = camera-relative: MoveDirection (thumbstick or WASD) projected on camera, plus vertical buttons
local function fly_step(hum, root)
	if not fly.bv or fly.bv.Parent ~= root or not fly.bg or fly.bg.Parent ~= root then
		fly_clear_movers()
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

	local cam = Workspace.CurrentCamera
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
	fly.bv.Velocity = v * CFG.fly.speed

	if spin.on then
		fly.bg.MaxTorque = Vector3.zero
	else
		fly.bg.MaxTorque = Vector3.new(1e9, 1e9, 1e9)
		if flat.Magnitude > 1e-3 then
			fly.bg.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
		end
	end
end

local function spin_stop()
	if spin.bav then
		spin.bav:Destroy()
		spin.bav = nil
	end
end

local function spin_step(root)
	if not spin.bav or spin.bav.Parent ~= root then
		spin_stop()
		local b = Instance.new("BodyAngularVelocity")
		b.MaxTorque = Vector3.new(0, 1e9, 0)
		b.P = 1e4
		b.Parent = root
		spin.bav = b
	end
	spin.bav.AngularVelocity = Vector3.new(0, CFG.spin.speed, 0)
end

local function speed_restore()
	local _, hum = get_parts()
	if hum then
		hum.WalkSpeed = speed.original or 16
	end
end

-- walkfling: velocity spike on Heartbeat, restored on RenderStepped/Stepped so your own movement stays normal
local function walkfling_start()
	task.spawn(function()
		local flip = 0.1
		while wf.on and S.alive do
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

local function fling_run()
	if fling.busy then
		return
	end
	local tp = fling.target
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
		-- put ourselves back and kill leftover momentum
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

-- single per-frame driver for fly / speed / spin
track(RunService.Heartbeat:Connect(function()
	if not S.alive then
		return
	end
	local _, hum, root = get_parts()
	if not root then
		return
	end
	if speed.on then
		hum.WalkSpeed = CFG.walk.speed
	end
	if spin.on then
		spin_step(root)
	end
	if fly.on then
		fly_step(hum, root)
	end
end))

track(UserInputService.JumpRequest:Connect(function()
	if not (jump.on and S.alive) or fly.on then
		return
	end
	local _, hum = get_parts()
	if hum then
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
	end
end))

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

local function is_pointer(i)
	return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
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
				local root_gui = target.Parent
				local max_x = root_gui.AbsoluteSize.X - target.AbsoluteSize.X
				local max_y = root_gui.AbsoluteSize.Y - target.AbsoluteSize.Y
				local nx = math.clamp(start_ui.X.Offset + d.X, 0, math.max(max_x, 0))
				local ny = math.clamp(start_ui.Y.Offset + d.Y, 0, math.max(max_y, 0))
				target.Position = UDim2.fromOffset(nx, ny)
			end
		end
	end))
end

-- ===== ui =====
local gui = new("ScreenGui", {
	Name = HttpService:GenerateGUID(false),
	ResetOnSpawn = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 999,
	IgnoreGuiInset = true,
})
local parented = pcall(function()
	gui.Parent = (gethui and gethui()) or CoreGui
end)
if not parented or not gui.Parent then
	gui.Parent = lp:WaitForChild("PlayerGui")
end

local WIN_W, WIN_H, BAR_H = 300, 390, 38
local window = new("Frame", {
	Size = UDim2.fromOffset(WIN_W, WIN_H),
	Position = UDim2.fromOffset(20, 70),
	BackgroundColor3 = T.bg,
	Parent = gui,
}, { corner(12), stroke(T.accent, 1.5) })

local bar = new("Frame", {
	Size = UDim2.new(1, 0, 0, BAR_H),
	BackgroundColor3 = T.panel,
	Parent = window,
}, { corner(12) })
new("TextLabel", {
	Size = UDim2.new(1, -90, 1, 0),
	Position = UDim2.fromOffset(14, 0),
	BackgroundTransparency = 1,
	Text = CFG.title,
	TextColor3 = T.text,
	Font = Enum.Font.GothamBold,
	TextSize = 15,
	TextXAlignment = Enum.TextXAlignment.Left,
	Parent = bar,
})

local function bar_button(text, x_off, color)
	return new("TextButton", {
		Size = UDim2.fromOffset(28, 26),
		Position = UDim2.new(1, x_off, 0.5, -13),
		BackgroundColor3 = color,
		Text = text,
		TextColor3 = T.text,
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		AutoButtonColor = true,
		Parent = bar,
	}, { corner(7) })
end
local btn_min = bar_button("-", -68, T.panel2)
local btn_close = bar_button("x", -36, T.danger)

local body = new("ScrollingFrame", {
	Size = UDim2.new(1, -12, 1, -(BAR_H + 10)),
	Position = UDim2.fromOffset(6, BAR_H + 4),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 3,
	ScrollBarImageColor3 = T.accent,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y,
	Parent = window,
}, {
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	new("UIPadding", { PaddingBottom = UDim.new(0, 6) }),
})

local order = 0
local function next_order()
	order = order + 1
	return order
end

local function add_section(text)
	new("TextLabel", {
		Size = UDim2.new(1, -6, 0, 20),
		BackgroundTransparency = 1,
		Text = string.upper(text),
		TextColor3 = T.accent,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = next_order(),
		Parent = body,
	})
end

local function add_toggle(text, cb)
	local row = new("TextButton", {
		Size = UDim2.new(1, -6, 0, 38),
		BackgroundColor3 = T.panel,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = next_order(),
		Parent = body,
	}, { corner(8) })
	new("TextLabel", {
		Size = UDim2.new(1, -70, 1, 0),
		Position = UDim2.fromOffset(12, 0),
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = T.text,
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
	local state = false
	local function set(v)
		state = v
		TweenService:Create(pill, TweenInfo.new(0.15), { BackgroundColor3 = v and T.accent or T.off }):Play()
		TweenService:Create(knob, TweenInfo.new(0.15), {
			Position = v and UDim2.fromOffset(22, 2) or UDim2.fromOffset(2, 2),
		}):Play()
		cb(v)
	end
	row.Activated:Connect(function()
		set(not state)
	end)
	return set
end

local function add_stepper(text, c)
	local row = new("Frame", {
		Size = UDim2.new(1, -6, 0, 38),
		BackgroundColor3 = T.panel,
		LayoutOrder = next_order(),
		Parent = body,
	}, { corner(8) })
	new("TextLabel", {
		Size = UDim2.new(1, -150, 1, 0),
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
		Size = UDim2.fromOffset(44, 26),
		Position = UDim2.new(1, -92, 0.5, -13),
		BackgroundTransparency = 1,
		Text = tostring(c.speed),
		TextColor3 = T.text,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		Parent = row,
	})
	local function mk(label, x, delta)
		local b = new("TextButton", {
			Size = UDim2.fromOffset(30, 26),
			Position = UDim2.new(1, x, 0.5, -13),
			BackgroundColor3 = T.panel2,
			Text = label,
			TextColor3 = T.text,
			Font = Enum.Font.GothamBold,
			TextSize = 16,
			Parent = row,
		}, { corner(7) })
		b.Activated:Connect(function()
			c.speed = math.clamp(c.speed + delta * c.step, c.min, c.max)
			val.Text = tostring(c.speed)
		end)
	end
	mk("-", -126, -1)
	mk("+", -42, 1)
end

local function add_button(text, color, cb)
	local b = new("TextButton", {
		Size = UDim2.new(1, -6, 0, 36),
		BackgroundColor3 = color,
		Text = text,
		TextColor3 = T.text,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		LayoutOrder = next_order(),
		Parent = body,
	}, { corner(8) })
	b.Activated:Connect(cb)
	return b
end

-- movement
add_section("Movement")
add_toggle("Fly", function(on)
	fly.on = on
	fly.up, fly.down = false, false
	if not on then
		fly_stop()
	end
end)
add_stepper("Fly speed", CFG.fly)
add_toggle("Speed", function(on)
	speed.on = on
	if on then
		local _, hum = get_parts()
		if hum and not speed.original then
			speed.original = hum.WalkSpeed
		end
	else
		speed_restore()
		speed.original = nil
	end
end)
add_stepper("Walk speed", CFG.walk)
add_toggle("Infinite jump", function(on)
	jump.on = on
end)
add_toggle("Spin", function(on)
	spin.on = on
	if not on then
		spin_stop()
	end
end)
add_stepper("Spin speed", CFG.spin)

-- fling
add_section("Fling")
add_toggle("Walkfling", function(on)
	wf.on = on
	if on then
		walkfling_start()
	end
end)

local plist = new("ScrollingFrame", {
	Size = UDim2.new(1, -6, 0, 110),
	BackgroundColor3 = T.panel,
	BorderSizePixel = 0,
	ScrollBarThickness = 3,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	LayoutOrder = next_order(),
	Parent = body,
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

local player_buttons = {}
local function paint_players()
	for p, b in pairs(player_buttons) do
		b.BackgroundColor3 = (p == fling.target) and T.accent or T.panel2
	end
end

local function remove_player_button(p)
	local b = player_buttons[p]
	if b then
		b:Destroy()
		player_buttons[p] = nil
	end
	if fling.target == p then
		fling.target = nil
	end
end

local function add_player_button(p)
	if p == lp or player_buttons[p] then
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
		Parent = plist,
	}, { corner(6) })
	b.Activated:Connect(function()
		fling.target = p
		paint_players()
	end)
	player_buttons[p] = b
end

for _, p in ipairs(Players:GetPlayers()) do
	add_player_button(p)
end
track(Players.PlayerAdded:Connect(add_player_button))
track(Players.PlayerRemoving:Connect(remove_player_button))

add_button("Fling selected player", T.accent, fling_run)

-- misc
add_section("Misc")

local unload

add_button("Unload hub", T.danger, function()
	unload()
end)

-- fly vertical pad (visible while fly is on, for touch users)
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
	if pad.Visible ~= fly.on then
		pad.Visible = fly.on
		if not fly.on then
			fly.up, fly.down = false, false
		end
	end
end))

toast = new("TextLabel", {
	Size = UDim2.fromOffset(220, 30),
	Position = UDim2.new(0.5, -110, 1, -90),
	BackgroundColor3 = T.panel,
	Text = "",
	TextColor3 = T.text,
	Font = Enum.Font.GothamMedium,
	TextSize = 13,
	Visible = false,
	Parent = gui,
}, { corner(8), stroke(T.accent, 1) })

-- floating button: tap = open/close window, drag = move
local fab = new("TextButton", {
	Size = UDim2.fromOffset(50, 50),
	Position = UDim2.fromOffset(20, 16),
	BackgroundColor3 = T.accent,
	Text = "F",
	TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.GothamBlack,
	TextSize = 22,
	AutoButtonColor = false,
	ZIndex = 10,
	Parent = gui,
}, { corner(25), stroke(Color3.new(1, 1, 1), 1.5) })

local minimized = false
local function set_minimized(v)
	minimized = v
	body.Visible = not v
	window.Size = v and UDim2.fromOffset(WIN_W, BAR_H) or UDim2.fromOffset(WIN_W, WIN_H)
end

make_draggable(fab, fab, function()
	window.Visible = not window.Visible
end)
make_draggable(bar, window, nil)

btn_min.Activated:Connect(function()
	set_minimized(not minimized)
end)
btn_close.Activated:Connect(function()
	window.Visible = false
end)

track(UserInputService.InputBegan:Connect(function(i, gp)
	if gp or i.UserInputType ~= Enum.UserInputType.Keyboard then
		return
	end
	if i.KeyCode == CFG.toggle_key then
		window.Visible = not window.Visible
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

-- ===== unload =====
unload = function()
	if not S.alive then
		return
	end
	S.alive = false
	wf.on, fly.on, spin.on, jump.on = false, false, false, false
	fly_stop()
	spin_stop()
	if speed.on then
		speed_restore()
	end
	speed.on = false
	for _, c in ipairs(conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	gui:Destroy()
	if env.Flizer and env.Flizer.unload == unload then
		env.Flizer = nil
	end
end

env.Flizer = { unload = unload }
notify("Flizer loaded")
