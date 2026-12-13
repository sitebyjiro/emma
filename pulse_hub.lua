-- file: pulse_hub.lua | executor: volt | purpose: run on your MAIN account; reports your server to pulse_server.py and controls pulse_alt.lua (follow, stay, distance, bring the alt to your server) from a small panel
-- Start pulse_server.py first, then run this on your main and pulse_alt.lua on your alt.
(function()
	if not game:IsLoaded() then game.Loaded:Wait() end
	local Players = game:GetService("Players")
	while not Players.LocalPlayer do task.wait() end

	local RunService = game:GetService("RunService")
	local UserInputService = game:GetService("UserInputService")
	local TweenService = game:GetService("TweenService")
	local HttpService = game:GetService("HttpService")
	local SoundService = game:GetService("SoundService")
	local Workspace = game:GetService("Workspace")
	local CoreGui = game:GetService("CoreGui")

	local env = (getgenv and getgenv()) or _G -- [unsupported getgenv: _G fallback]
	if type(env.PulseHub) == "table" and env.PulseHub.destroy then pcall(env.PulseHub.destroy) end

	local local_player = Players.LocalPlayer
	local K = {
		SAVE = "PulseHub.json", KEY_FILE = "MusicPlayerServer.key", SERVER = "http://127.0.0.1:5055",
		W = 260, H = 34 + 296, BAR_H = 34, BEAT = 1,
	}
	local http_request = (type(request) == "function" and request) or (type(http_request) == "function" and http_request)
		or (syn and syn.request) or (http and http.request) -- [unsupported request: hub cannot link]
	local cfg = { x = false, y = false, minimised = false, volume = 0.5, mute = false }
	local S = {
		dead = false, conns = {}, key = nil, url = nil, link = false, err = "Starting", status = nil,
		beat_busy = false, dragging = false, last_save = 0, dirty = false, sending = false,
	}
	local F = {}
	local U = {}
	local P = {
		carbon = Color3.fromRGB(14, 14, 17), layer = Color3.fromRGB(24, 24, 29), btn = Color3.fromRGB(20, 20, 23),
		hover = Color3.fromRGB(52, 88, 150), press = Color3.fromRGB(84, 138, 228), accent = Color3.fromRGB(84, 138, 228),
		text = Color3.fromRGB(234, 234, 240), dim = Color3.fromRGB(138, 138, 150),
		stroke_a = Color3.fromRGB(98, 98, 116), stroke_b = Color3.fromRGB(32, 32, 40),
		ok = Color3.fromRGB(96, 204, 146), warn = Color3.fromRGB(232, 174, 86),
	}

	-- settings -------------------------------------------------------------------
	pcall(function()
		if not (isfile and readfile and isfile(K.SAVE)) then return end -- [unsupported isfile/readfile: defaults only]
		local data = HttpService:JSONDecode(readfile(K.SAVE))
		for k, v in pairs(data) do if cfg[k] ~= nil and (type(v) == type(cfg[k]) or ((k == "x" or k == "y") and type(v) == "number")) then cfg[k] = v end end
	end)
	cfg.volume = math.clamp(tonumber(cfg.volume) or 0.5, 0, 1)
	function F.save(now)
		S.dirty = true
		if not now then return end
		S.dirty, S.last_save = false, os.clock()
		if writefile then pcall(writefile, K.SAVE, HttpService:JSONEncode(cfg)) end -- [unsupported writefile: not saved]
	end
	local function track(c) S.conns[#S.conns + 1] = c; return c end

	-- ui -----------------------------------------------------------------------------
	local function make(class, props, parent)
		local inst = Instance.new(class)
		for k, v in pairs(props) do inst[k] = v end
		if parent then inst.Parent = parent end
		return inst
	end
	local function corner(p, r) return make("UICorner", { CornerRadius = UDim.new(0, r or 6) }, p) end
	local function stroke(p, t)
		local s = make("UIStroke", { Thickness = 1, Color = Color3.new(1, 1, 1), Transparency = t or 0.2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, p)
		make("UIGradient", { Rotation = 90, Color = ColorSequence.new(P.stroke_a, P.stroke_b) }, s)
		return s
	end
	local function tween(inst, t, props)
		local tw = TweenService:Create(inst, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
		tw:Play()
		return tw
	end
	local function label(parent, text, props)
		local l = make("TextLabel", {
			BackgroundTransparency = 1, Text = text, Font = Enum.Font.GothamMedium, TextColor3 = P.text,
			TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd,
		}, parent)
		make("UITextSizeConstraint", { MaxTextSize = 13, MinTextSize = 6 }, l)
		for k, v in pairs(props or {}) do l[k] = v end
		return l
	end
	local function bar(parent, w, h, x, y, rot)
		return make("Frame", { Name = "IconBar", BackgroundColor3 = P.text, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(w, h), Position = UDim2.new(0.5, x, 0.5, y), Rotation = rot or 0 }, parent)
	end
	local function ring(parent, w, h, x, y, r)
		local f = make("Frame", { Name = "IconRing", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(w, h), Position = UDim2.new(0.5, x, 0.5, y) }, parent)
		corner(f, r)
		make("UIStroke", { Thickness = 2, Color = P.text }, f)
	end

	local gui_parent
	pcall(function() gui_parent = (gethui and gethui()) or CoreGui end) -- [unsupported gethui: CoreGui fallback]
	gui_parent = gui_parent or CoreGui
	pcall(function() for _, g in ipairs(gui_parent:GetChildren()) do if g.Name == "PulseHub_UI" then g:Destroy() end end end)
	local screen = make("ScreenGui", { Name = "PulseHub_UI", ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 61 })
	pcall(function() screen.Parent = gui_parent end)
	if not screen.Parent then screen.Parent = local_player:WaitForChild("PlayerGui") end

	local click_sound = make("Sound", { Name = "PulseClick", SoundId = "rbxassetid://6895079707", Volume = cfg.volume }, screen)
	local function click()
		if cfg.mute or cfg.volume <= 0 then return end
		click_sound.Volume = cfg.volume
		if not pcall(SoundService.PlayLocalSound, SoundService, click_sound) then pcall(click_sound.Play, click_sound) end
	end
	local is_touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	local function button(parent, props, on_click)
		local b = make("TextButton", { AutoButtonColor = false, BackgroundColor3 = P.btn, BackgroundTransparency = 0.05, Text = "", Size = UDim2.fromOffset(24, 24) }, parent)
		for k, v in pairs(props or {}) do b[k] = v end
		corner(b, 6); stroke(b, 0.35)
		local hovering = false
		b.MouseEnter:Connect(function() hovering = true; tween(b, 0.12, { BackgroundColor3 = P.hover }) end)
		b.MouseLeave:Connect(function() hovering = false; tween(b, 0.12, { BackgroundColor3 = P.btn }) end)
		b.MouseButton1Down:Connect(function() tween(b, 0.06, { BackgroundColor3 = P.press }) end)
		b.MouseButton1Up:Connect(function() tween(b, 0.12, { BackgroundColor3 = (hovering and not is_touch) and P.hover or P.btn }) end)
		if on_click then b.Activated:Connect(function() click(); on_click() end) end
		return b
	end
	local function text_button(parent, text, props, on_click)
		local b = button(parent, props, on_click)
		local l = label(b, text, { Name = "Label", Size = UDim2.new(1, -8, 0, 13), Position = UDim2.new(0, 4, 0.5, -6), TextXAlignment = Enum.TextXAlignment.Center })
		return b, l
	end

	local function viewport()
		local cam = Workspace.CurrentCamera
		return cam and cam.ViewportSize or Vector2.new(1280, 720)
	end
	local pos = { x = 0, y = 0 } -- own position variable; never read AbsolutePosition back
	function F.clamp_pos()
		local v = viewport()
		pos.x = math.clamp(pos.x, 0, math.max(0, v.X - K.W))
		pos.y = math.clamp(pos.y, 0, math.max(0, v.Y - K.BAR_H))
	end
	if type(cfg.x) == "number" and type(cfg.y) == "number" then pos.x, pos.y = cfg.x, cfg.y else local v = viewport(); pos.x, pos.y = v.X - K.W - 24, math.floor(v.Y * 0.25) end
	F.clamp_pos()

	U.win = make("Frame", { Name = "Window", Size = UDim2.fromOffset(K.W, cfg.minimised and K.BAR_H or K.H), Position = UDim2.fromOffset(pos.x, pos.y), BackgroundColor3 = P.carbon, BackgroundTransparency = 0.1, ClipsDescendants = true, Active = true }, screen)
	corner(U.win, 10); stroke(U.win, 0.1)
	U.title = make("Frame", { Name = "TitleBar", Size = UDim2.new(1, 0, 0, K.BAR_H), BackgroundColor3 = P.layer, BackgroundTransparency = 0.35, Active = true }, U.win)
	local logo = make("Frame", { Name = "Logo", BackgroundColor3 = P.accent, Size = UDim2.fromOffset(22, 22), Position = UDim2.fromOffset(8, 6) }, U.title)
	corner(logo, 6)
	ring(logo, 6, 6, 0, -3.5, 3); ring(logo, 12, 6, 0, 4.5, 3)
	label(U.title, "Pulse Hub", { Name = "Title", Size = UDim2.new(1, -110, 0, 15), Position = UDim2.fromOffset(38, 10), Font = Enum.Font.GothamBold })
	U.link_dot = make("Frame", { Name = "LinkDot", BackgroundColor3 = P.warn, Size = UDim2.fromOffset(8, 8), Position = UDim2.new(1, -74, 0, 13) }, U.title)
	corner(U.link_dot, 4)
	local bmin = button(U.title, { Name = "Minimise", Position = UDim2.new(1, -58, 0, 5) }, function() F.set_minimised(not cfg.minimised) end)
	bar(bmin, 10, 2, 0, 0)
	local bclose = button(U.title, { Name = "Close", Position = UDim2.new(1, -30, 0, 5) }, function() F.destroy() end)
	bar(bclose, 12, 2, 0, 0, 45); bar(bclose, 12, 2, 0, 0, -45)

	local body = make("Frame", { Name = "Body", BackgroundTransparency = 1, Position = UDim2.fromOffset(10, K.BAR_H + 8), Size = UDim2.new(1, -20, 0, K.H - K.BAR_H - 14) }, U.win)
	local function line(y, name)
		label(body, name, { Name = name .. "Label", Size = UDim2.fromOffset(52, 13), Position = UDim2.fromOffset(0, y), TextColor3 = P.dim })
		return label(body, "-", { Name = name, Size = UDim2.new(1, -56, 0, 13), Position = UDim2.fromOffset(56, y) })
	end
	U.link = line(0, "Link")
	U.alt = line(18, "Alt")
	U.doing = line(36, "Doing")
	U.where = line(54, "Server")

	-- row 1: follow / stay
	U.btn_follow, U.follow_label = text_button(body, "Follow me", { Name = "Follow", Size = UDim2.new(0.5, -3, 0, 26), Position = UDim2.fromOffset(0, 74) }, function()
		F.control({ mode = "follow", follow_id = local_player.UserId })
	end)
	U.btn_stay, U.stay_label = text_button(body, "Stay", { Name = "Stay", Size = UDim2.new(0.5, -3, 0, 26), Position = UDim2.new(0.5, 3, 0, 74) }, function()
		F.control({ mode = "stay" })
	end)
	-- row 2: bring alt + distance
	U.btn_bring, U.bring_label = text_button(body, "Bring alt here", { Name = "Bring", Size = UDim2.new(0.5, -3, 0, 26), Position = UDim2.fromOffset(0, 106) }, function()
		F.bring()
	end)
	local dist_box = make("Frame", { Name = "Distance", BackgroundTransparency = 1, Size = UDim2.new(0.5, -3, 0, 26), Position = UDim2.new(0.5, 3, 0, 106) }, body)
	local bless = button(dist_box, { Name = "Closer", Size = UDim2.fromOffset(26, 26), Position = UDim2.fromOffset(0, 0) }, function() F.nudge_dist(-1) end)
	bar(bless, 10, 2, 0, 0)
	local bmore = button(dist_box, { Name = "Further", Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -26, 0, 0) }, function() F.nudge_dist(1) end)
	bar(bmore, 10, 2, 0, 0); bar(bmore, 2, 10, 0, 0)
	U.dist = label(dist_box, "4 studs", { Name = "Value", Size = UDim2.new(1, -60, 0, 13), Position = UDim2.new(0, 30, 0.5, -6), TextXAlignment = Enum.TextXAlignment.Center })
	U.hint = label(body, "Run pulse_alt.lua on your alt", { Name = "Hint", Size = UDim2.new(1, 0, 0, 11), Position = UDim2.fromOffset(0, 138), TextColor3 = P.dim })

	-- music: paste a link, the server plays it into CABLE Input (the alt's mic)
	make("Frame", { Name = "Divider", BackgroundColor3 = P.stroke_b, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromOffset(0, 156) }, body)
	U.now = line(164, "Now")
	U.next = line(182, "Next")
	local link_bar = make("Frame", { Name = "LinkBar", BackgroundColor3 = P.btn, BackgroundTransparency = 0.05, Size = UDim2.new(1, -62, 0, 26), Position = UDim2.fromOffset(0, 202) }, body)
	corner(link_bar, 6); U.link_stroke = stroke(link_bar, 0.35)
	U.url = make("TextBox", {
		Name = "Url", BackgroundTransparency = 1, ClearTextOnFocus = false, Text = "", PlaceholderText = "Paste a music link...",
		PlaceholderColor3 = P.dim, TextColor3 = P.text, Font = Enum.Font.GothamMedium, TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ClipsDescendants = true,
		Size = UDim2.new(1, -16, 1, 0), Position = UDim2.fromOffset(8, 0),
	}, link_bar)
	track(U.url.FocusLost:Connect(function(enter) if enter then click(); F.add_song() end end))
	track(U.url.Focused:Connect(function() tween(U.link_stroke, 0.12, { Transparency = 0 }) end))
	track(U.url.FocusLost:Connect(function() tween(U.link_stroke, 0.12, { Transparency = 0.35 }) end))
	U.btn_play = text_button(body, "Play", { Name = "Play", Size = UDim2.fromOffset(56, 26), Position = UDim2.new(1, -56, 0, 202) }, function() F.add_song() end)
	local third = UDim2.new(1 / 3, -4, 0, 26)
	U.btn_mpause, U.mpause_label = text_button(body, "Pause", { Name = "MusicPause", Size = third, Position = UDim2.fromOffset(0, 234) }, function() F.music({ op = "pause" }) end)
	text_button(body, "Skip", { Name = "Skip", Size = third, Position = UDim2.new(1 / 3, 2, 0, 234) }, function() F.music({ op = "skip" }) end)
	text_button(body, "Stop", { Name = "Stop", Size = third, Position = UDim2.new(2 / 3, 4, 0, 234) }, function() F.music({ op = "stop" }) end)
	label(body, "Volume", { Name = "VolLabel", Size = UDim2.fromOffset(52, 13), Position = UDim2.fromOffset(0, 272), TextColor3 = P.dim })
	local vol_box = make("Frame", { Name = "Volume", BackgroundTransparency = 1, Size = UDim2.new(1, -56, 0, 26), Position = UDim2.fromOffset(56, 266) }, body)
	local vless = button(vol_box, { Name = "VolDown", Size = UDim2.fromOffset(26, 26) }, function() F.nudge_volume(-0.1) end)
	bar(vless, 10, 2, 0, 0)
	local vmore = button(vol_box, { Name = "VolUp", Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -26, 0, 0) }, function() F.nudge_volume(0.1) end)
	bar(vmore, 10, 2, 0, 0); bar(vmore, 2, 10, 0, 0)
	local vtrack = make("Frame", { Name = "Track", BackgroundColor3 = P.layer, BorderSizePixel = 0, Size = UDim2.new(1, -68, 0, 6), Position = UDim2.new(0, 34, 0.5, -3) }, vol_box)
	corner(vtrack, 3)
	U.vol_fill = make("Frame", { Name = "Fill", BackgroundColor3 = P.accent, BorderSizePixel = 0, Size = UDim2.new(0.6, 0, 1, 0) }, vtrack)
	corner(U.vol_fill, 3)

	-- server link ----------------------------------------------------------------------
	function F.server_info()
		if S.key and S.url then return true end
		if not readfile then return false end
		for _, name in ipairs({ K.KEY_FILE, "MusicPlayerServer.json" }) do
			local okr, raw = pcall(readfile, name)
			if okr and type(raw) == "string" and raw ~= "" then
				local ok, data = pcall(HttpService.JSONDecode, HttpService, raw)
				if ok and type(data) == "table" and type(data.key) == "string" then
					S.key, S.url = data.key, (type(data.url) == "string" and data.url or K.SERVER)
					return true
				end
				local plain = raw:gsub("%s+", "")
				if plain ~= "" and not plain:find("[{}]") then S.key, S.url = plain, K.SERVER; return true end
			end
		end
		return false
	end
	function F.http(method, path, body)
		if not http_request then return nil, "No request()" end
		if not F.server_info() then return nil, "Start server" end
		local ok, res = pcall(http_request, {
			Url = S.url .. path, Method = method,
			Headers = { ["Content-Type"] = "application/json", ["X-API-Key"] = S.key },
			Body = (body and next(body)) and HttpService:JSONEncode(body) or (method == "POST" and "{}" or nil),
		})
		if not ok or type(res) ~= "table" or not res.StatusCode or res.StatusCode == 0 then return nil, "Server offline" end
		if res.StatusCode == 401 then S.key, S.url = nil, nil; return nil, "Bad key" end
		local dok, data = pcall(HttpService.JSONDecode, HttpService, res.Body or "")
		if not dok or type(data) ~= "table" then return nil, "Bad reply" end
		if res.StatusCode >= 400 then return nil, tostring(data.error or ("HTTP " .. res.StatusCode)) end
		return data
	end

	function F.alt_online() local s = S.status; return s ~= nil and s.alt_online == true end
	function F.alt_here()
		local s = S.status
		if not (s and s.alt_online and type(s.alt) == "table") then return false end
		return tostring(s.alt.job or "") == game.JobId and (tonumber(s.alt.place) or 0) == game.PlaceId
	end

	function F.refresh()
		if S.dead then return end
		U.link_dot.BackgroundColor3 = S.link and (F.alt_online() and P.ok or P.warn) or P.warn
		U.link.Text, U.link.TextColor3 = S.link and "Server linked" or tostring(S.err), S.link and P.ok or P.warn
		local s = S.status
		local c = s and s.cmd or {}
		local a = s and s.alt or {}
		if not F.alt_online() then
			U.alt.Text, U.alt.TextColor3 = "Offline", P.warn
			U.doing.Text, U.where.Text = "-", "-"
			U.where.TextColor3 = P.text
		else
			U.alt.Text, U.alt.TextColor3 = tostring(a.display or a.name or "?"), P.text
			U.doing.Text = tostring(a.state or "-")
			if F.alt_here() then
				U.where.Text, U.where.TextColor3 = (a.sees_target and "Same server" or "Same server, can't see you"), a.sees_target and P.ok or P.warn
			else
				U.where.Text, U.where.TextColor3 = "Different server", P.warn
			end
		end
		local following_me = c.mode == "follow" and (tonumber(c.follow_id) or 0) == local_player.UserId
		U.follow_label.TextColor3 = following_me and P.accent or P.text
		U.stay_label.TextColor3 = c.mode == "stay" and P.accent or P.text
		U.dist.Text = tostring(tonumber(c.dist) or 4) .. " studs"
		U.bring_label.Text = F.alt_here() and "Alt is here" or "Bring alt here"
		U.bring_label.TextColor3 = F.alt_here() and P.dim or P.text
		F.refresh_music()
		if S.link and S.not_main then
			U.hint.Text, U.hint.TextColor3 = "Wrong account: run this on your main", P.warn
			U.link.Text, U.link.TextColor3 = "Not your main", P.warn
		elseif S.link and F.alt_online() and c.mode == "follow" and (tonumber(c.follow_id) or 0) ~= local_player.UserId then
			U.hint.Text, U.hint.TextColor3 = "Alt follows someone else: press Follow me", P.warn
		elseif S.link and not F.alt_online() then
			U.hint.Text, U.hint.TextColor3 = "Run pulse_alt.lua on your alt", P.dim
		elseif S.link then
			U.hint.Text, U.hint.TextColor3 = "Alt mic: CABLE Output, unmuted", P.dim
		end
		if S.flash and os.clock() < (S.flash_until or 0) then U.hint.Text, U.hint.TextColor3 = S.flash, P.warn end
	end
	local function mtime(s) s = math.floor(tonumber(s) or 0); return string.format("%d:%02d", s // 60, s % 60) end
	function F.refresh_music()
		local m = S.status and S.status.music
		if type(m) ~= "table" then
			U.now.Text, U.now.TextColor3 = S.link and "Update pulse_server.py" or "-", S.link and P.warn or P.text
			U.next.Text = "-"
			return
		end
		local n = m.now
		if type(n) == "table" then
			U.now.Text = (m.paused and "[paused] " or "") .. tostring(n.title or "?")
			U.now.TextColor3 = m.paused and P.warn or P.text
		else
			U.now.Text, U.now.TextColor3 = "Nothing playing", P.dim
		end
		if m.error and m.error ~= "" then
			U.next.Text, U.next.TextColor3 = tostring(m.error), P.warn
		else
			local q = type(m.queue) == "table" and m.queue[1]
			local t = type(n) == "table" and (mtime(n.pos) .. ((tonumber(n.dur) or 0) > 0 and (" / " .. mtime(n.dur)) or "")) or ""
			local nx = q and (tostring(q.title):gsub("^https?://", "")) or "queue empty"
			U.next.Text = (t ~= "" and (t .. "  |  ") or "") .. nx .. ((tonumber(m.count) or 0) > 1 and (" (+" .. (m.count - 1) .. ")") or "")
			U.next.TextColor3 = P.text
		end
		U.mpause_label.Text = m.paused and "Resume" or "Pause"
		U.vol_fill.Size = UDim2.new(math.clamp(tonumber(m.volume) or 0, 0, 1), 0, 1, 0)
	end
	function F.set_minimised(v)
		cfg.minimised = v and true or false
		tween(U.win, 0.16, { Size = UDim2.fromOffset(K.W, cfg.minimised and K.BAR_H or K.H) })
		F.save(); return cfg.minimised
	end

	function F.beat()
		local bdata, err = F.http("POST", "/main/beat", { user_id = local_player.UserId, place = game.PlaceId, job = game.JobId })
		if S.dead then return end
		S.not_main = bdata ~= nil and bdata.not_main == true
		if err then S.link, S.err = false, err; F.refresh(); return end
		local data, err2 = F.http("GET", "/status")
		if S.dead then return end
		S.link = data ~= nil and data.ok == true
		S.err = err2 or (data and "Linked" or "Failed")
		if data then S.status = data end
		F.refresh()
	end
	function F.control(body)
		if S.not_main and (body.follow_id or body.action) then -- never let the alt make itself the main
			S.flash, S.flash_until = "Not your main: can't change follow/join", os.clock() + 4
			F.refresh(); return
		end
		F.post("/control", body)
	end
	function F.music(body) F.post("/music", body) end
	function F.add_song()
		local url = (U.url.Text or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if url == "" then return end
		U.url.Text = ""
		F.music({ op = "add", url = url, by = local_player.DisplayName })
	end
	function F.nudge_volume(d)
		local m = S.status and S.status.music or {}
		F.music({ op = "volume", value = math.clamp(math.floor(((tonumber(m.volume) or 0.6) + d) * 10 + 0.5) / 10, 0, 1) })
	end
	function F.post(path, body)
		if S.sending then return end
		S.sending = true
		task.spawn(function()
			local data, err = F.http("POST", path, body)
			S.sending = false
			if S.dead then return end
			if data and data.ok then
				S.status = data
			else
				S.flash, S.flash_until = tostring(err), os.clock() + 4
			end
			F.refresh()
		end)
	end
	function F.bring()
		if F.alt_here() then return end
		if game.JobId == "" then U.hint.Text, U.hint.TextColor3 = "No JobId here (Studio?)", P.warn; return end
		-- follow me too, so the alt starts walking over as soon as it lands
		F.control({ action = "join", place = game.PlaceId, job = game.JobId, mode = "follow", follow_id = local_player.UserId })
	end
	function F.nudge_dist(d)
		local c = S.status and S.status.cmd or {}
		local n = math.clamp((tonumber(c.dist) or 4) + d, 2, 20)
		F.control({ dist = n })
	end

	-- input + loops ----------------------------------------------------------------------------
	local drag_start, drag_origin
	track(U.title.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			S.dragging, drag_start, drag_origin = true, input.Position, Vector2.new(pos.x, pos.y)
		end
	end))
	track(UserInputService.InputChanged:Connect(function(input)
		if not S.dragging or not drag_start then return end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
		local d = input.Position - drag_start
		pos.x, pos.y = drag_origin.X + d.X, drag_origin.Y + d.Y
		F.clamp_pos()
		U.win.Position = UDim2.fromOffset(pos.x, pos.y)
	end))
	track(UserInputService.InputEnded:Connect(function(input)
		if S.dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			S.dragging = false
			cfg.x, cfg.y = pos.x, pos.y
			F.save()
		end
	end))
	local beat_acc = K.BEAT
	track(RunService.Heartbeat:Connect(function(dt)
		if S.dead then return end
		beat_acc += dt
		if beat_acc >= K.BEAT and not S.beat_busy then
			beat_acc = 0
			S.beat_busy = true
			task.spawn(function()
				local ok, e = pcall(F.beat)
				if not ok then S.link = false; S.err = "Beat error"; warn("[PulseHub] beat:", e); pcall(F.refresh) end
				S.beat_busy = false
			end)
		end
		if S.dirty and os.clock() - S.last_save > 1 then F.save(true) end
	end))
	local function watch_camera()
		local cam = Workspace.CurrentCamera
		if cam then track(cam:GetPropertyChangedSignal("ViewportSize"):Connect(function() F.clamp_pos(); U.win.Position = UDim2.fromOffset(pos.x, pos.y) end)) end
	end
	watch_camera()
	track(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watch_camera))

	function F.destroy()
		if S.dead then return end
		F.save(true)
		S.dead = true
		for _, c in ipairs(S.conns) do pcall(function() c:Disconnect() end) end
		S.conns = {}
		tween(U.win, 0.12, { BackgroundTransparency = 1 })
		task.delay(0.13, function() pcall(screen.Destroy, screen) end)
		if env.PulseHub == F.api then env.PulseHub = nil end
	end

	F.api = {
		version = 1, beat = F.beat, control = F.control, bring = F.bring, set_minimised = F.set_minimised,
		state = function()
			return { link = S.link, err = S.err, alt_online = F.alt_online(), alt_here = F.alt_here(),
				status = S.status, minimised = cfg.minimised, x = pos.x, y = pos.y, dead = S.dead }
		end,
		gui = function() return screen end, destroy = F.destroy,
	}
	env.PulseHub = F.api

	local missing = {}
	if not http_request then missing[#missing + 1] = "request" end
	if not readfile then missing[#missing + 1] = "readfile" end
	if #missing > 0 then U.hint.Text, U.hint.TextColor3 = "Missing: " .. table.concat(missing, ", "), P.warn end
	F.refresh()
end)()
