(function()
	local env_cfg = (getgenv and getgenv()) or _G
	local MAIN_ID = tonumber(env_cfg.EmmaMainId)
	if not MAIN_ID or MAIN_ID <= 0 then
		error("[emma] Run emma.lua first (MAIN_ID comes from config.lua)")
	end
	local MUSIC_FOR_EVERYONE = true
	local MAIN_ONLY_MUSIC = {}
	local COOLDOWN = 4
	local MAX_PER_PLAYER = 3
	local REPLY_IN_CHAT = false
	local LEAVE_WHEN_MAIN_LEAVES = true

	if not game:IsLoaded() then game.Loaded:Wait() end
	local Players = game:GetService("Players")
	while not Players.LocalPlayer do task.wait() end

	local RunService = game:GetService("RunService")
	local UserInputService = game:GetService("UserInputService")
	local TweenService = game:GetService("TweenService")
	local HttpService = game:GetService("HttpService")
	local TextChatService = game:GetService("TextChatService")
	local Workspace = game:GetService("Workspace")
	local CoreGui = game:GetService("CoreGui")

	local env = (getgenv and getgenv()) or _G
	if type(env.EmmaAlt) == "table" and env.EmmaAlt.destroy then pcall(env.EmmaAlt.destroy) end

	local me = Players.LocalPlayer
	local K = { SAVE = "EmmaAlt.json", W = 230, H = 34 + 122, BAR_H = 34, STEP = 0.1, FAR = 60, CLOSE = 1.5, PREFIX = "!",
		KEY_FILE = "MusicPlayerServer.key", SERVER = "http://127.0.0.1:5055" }
	local http_request = (type(request) == "function" and request) or (type(http_request) == "function" and http_request)
		or (syn and syn.request) or (http and http.request)
	local cfg = { x = false, y = false, minimised = false, mode = "follow", dist = 3 }
	local S = { dead = false, conns = {}, state = "starting", moving = false, dragging = false, dirty = false, last_save = 0, seen = {}, seen_n = 0, cool = {}, main_seen = false, leaving = false, main_gone_since = nil }
	local F, U = {}, {}
	local P = {
		carbon = Color3.fromRGB(14, 14, 17), layer = Color3.fromRGB(24, 24, 29), btn = Color3.fromRGB(20, 20, 23),
		hover = Color3.fromRGB(150, 70, 120), press = Color3.fromRGB(228, 104, 176), accent = Color3.fromRGB(228, 104, 176),
		text = Color3.fromRGB(234, 234, 240), dim = Color3.fromRGB(138, 138, 150),
		stroke_a = Color3.fromRGB(98, 98, 116), stroke_b = Color3.fromRGB(32, 32, 40),
		ok = Color3.fromRGB(96, 204, 146), warn = Color3.fromRGB(232, 174, 86),
	}

	pcall(function()
		if not (isfile and readfile and isfile(K.SAVE)) then return end
		local data = HttpService:JSONDecode(readfile(K.SAVE))
		for k, v in pairs(data) do
			if cfg[k] ~= nil and (type(v) == type(cfg[k]) or ((k == "x" or k == "y") and type(v) == "number")) then cfg[k] = v end
		end
	end)
	if cfg.mode ~= "follow" and cfg.mode ~= "stay" then cfg.mode = "follow" end
	cfg.dist = math.clamp(tonumber(cfg.dist) or 3, 2, 20)
	function F.save(now)
		S.dirty = true
		if not now then return end
		S.dirty, S.last_save = false, os.clock()
		if writefile then pcall(writefile, K.SAVE, HttpService:JSONEncode(cfg)) end
	end
	local function track(c) S.conns[#S.conns + 1] = c; return c end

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
	end
	local function tween(inst, t, props)
		local tw = TweenService:Create(inst, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
		tw:Play()
		return tw
	end
	local function label(parent, text, props)
		local l = make("TextLabel", {
			BackgroundTransparency = 1, Text = text, Font = Enum.Font.GothamMedium, TextColor3 = P.text, TextScaled = true,
			TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd,
		}, parent)
		make("UITextSizeConstraint", { MaxTextSize = 13, MinTextSize = 6 }, l)
		for k, v in pairs(props or {}) do l[k] = v end
		return l
	end
	local function bar(parent, w, h, rot)
		return make("Frame", { BackgroundColor3 = P.text, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(w, h), Position = UDim2.fromScale(0.5, 0.5), Rotation = rot or 0 }, parent)
	end
	local function button(parent, props, on_click)
		local b = make("TextButton", { AutoButtonColor = false, BackgroundColor3 = P.btn, BackgroundTransparency = 0.05, Text = "", Size = UDim2.fromOffset(24, 24) }, parent)
		for k, v in pairs(props or {}) do b[k] = v end
		corner(b, 6); stroke(b, 0.35)
		b.MouseEnter:Connect(function() tween(b, 0.12, { BackgroundColor3 = P.hover }) end)
		b.MouseLeave:Connect(function() tween(b, 0.12, { BackgroundColor3 = P.btn }) end)
		b.MouseButton1Down:Connect(function() tween(b, 0.06, { BackgroundColor3 = P.press }) end)
		b.MouseButton1Up:Connect(function() tween(b, 0.12, { BackgroundColor3 = P.btn }) end)
		if on_click then b.Activated:Connect(on_click) end
		return b
	end

	local gui_parent
	pcall(function() gui_parent = (gethui and gethui()) or CoreGui end)
	gui_parent = gui_parent or CoreGui
	pcall(function() for _, g in ipairs(gui_parent:GetChildren()) do if g.Name == "EmmaAlt_UI" then g:Destroy() end end end)
	local screen = make("ScreenGui", { Name = "EmmaAlt_UI", ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 63 })
	pcall(function() screen.Parent = gui_parent end)
	if not screen.Parent then screen.Parent = me:WaitForChild("PlayerGui") end

	local function viewport()
		local cam = Workspace.CurrentCamera
		return cam and cam.ViewportSize or Vector2.new(1280, 720)
	end
	local pos = { x = 0, y = 0 }
	function F.clamp_pos()
		local v = viewport()
		pos.x = math.clamp(pos.x, 0, math.max(0, v.X - K.W))
		pos.y = math.clamp(pos.y, 0, math.max(0, v.Y - K.BAR_H))
	end
	if type(cfg.x) == "number" and type(cfg.y) == "number" then pos.x, pos.y = cfg.x, cfg.y
	else local v = viewport(); pos.x, pos.y = v.X - K.W - 24, math.floor(v.Y * 0.3) end
	F.clamp_pos()

	U.win = make("Frame", { Name = "Window", Size = UDim2.fromOffset(K.W, cfg.minimised and K.BAR_H or K.H), Position = UDim2.fromOffset(pos.x, pos.y), BackgroundColor3 = P.carbon, BackgroundTransparency = 0.1, ClipsDescendants = true, Active = true }, screen)
	corner(U.win, 10); stroke(U.win, 0.1)
	U.title = make("Frame", { Name = "TitleBar", Size = UDim2.new(1, 0, 0, K.BAR_H), BackgroundColor3 = P.layer, BackgroundTransparency = 0.35, Active = true }, U.win)
	local logo = make("Frame", { BackgroundColor3 = P.accent, Size = UDim2.fromOffset(22, 22), Position = UDim2.fromOffset(8, 6) }, U.title)
	corner(logo, 6)
	label(logo, "E", { Font = Enum.Font.GothamBlack, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(1, 0, 0, 14), Position = UDim2.fromOffset(0, 4) })
	label(U.title, "Emma Alt", { Size = UDim2.new(1, -110, 0, 15), Position = UDim2.fromOffset(38, 10), Font = Enum.Font.GothamBold })
	U.dot = make("Frame", { BackgroundColor3 = P.warn, Size = UDim2.fromOffset(8, 8), Position = UDim2.new(1, -74, 0, 13) }, U.title)
	corner(U.dot, 4)
	local bmin = button(U.title, { Position = UDim2.new(1, -58, 0, 5) }, function() F.set_minimised(not cfg.minimised) end)
	bar(bmin, 10, 2)
	local bclose = button(U.title, { Position = UDim2.new(1, -30, 0, 5) }, function() F.destroy() end)
	bar(bclose, 12, 2, 45); bar(bclose, 12, 2, -45)

	local body = make("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(10, K.BAR_H + 8), Size = UDim2.new(1, -20, 0, K.H - K.BAR_H - 14) }, U.win)
	local function line(y, name)
		label(body, name, { Size = UDim2.fromOffset(52, 13), Position = UDim2.fromOffset(0, y), TextColor3 = P.dim })
		return label(body, "-", { Size = UDim2.new(1, -56, 0, 13), Position = UDim2.fromOffset(56, y) })
	end
	U.main = line(0, "Main")
	U.mode = line(18, "Mode")
	U.last = line(36, "Last cmd")
	U.btn_mode = button(body, { Size = UDim2.new(0.5, -3, 0, 26), Position = UDim2.fromOffset(0, 60) }, function() F.set_mode(cfg.mode == "follow" and "stay" or "follow") end)
	U.mode_label = label(U.btn_mode, "Stay", { Size = UDim2.new(1, -10, 0, 13), Position = UDim2.new(0, 5, 0.5, -6), TextXAlignment = Enum.TextXAlignment.Center })
	U.btn_come = button(body, { Size = UDim2.new(0.5, -3, 0, 26), Position = UDim2.new(0.5, 3, 0, 60) }, function() F.come() end)
	label(U.btn_come, "Go to main", { Size = UDim2.new(1, -10, 0, 13), Position = UDim2.new(0, 5, 0.5, -6), TextXAlignment = Enum.TextXAlignment.Center })
	U.hint = label(body, "Anyone: /music <song>  Main: !follow !stay", { Size = UDim2.new(1, 0, 0, 11), Position = UDim2.fromOffset(0, 96), TextColor3 = P.dim })

	function F.main_player() return Players:GetPlayerByUserId(MAIN_ID) end
	function F.my_root()
		local ch = me.Character
		return ch and ch:FindFirstChild("HumanoidRootPart"), ch and ch:FindFirstChildOfClass("Humanoid")
	end
	function F.main_root()
		local mp = F.main_player()
		return mp and mp.Character and mp.Character:FindFirstChild("HumanoidRootPart"), mp
	end
	function F.goal(tr) return (tr.CFrame * CFrame.new(1.5, 0, cfg.dist)).Position end

	function F.leave_game()
		if S.leaving or S.dead or me.UserId == MAIN_ID then return end
		S.leaving = true
		S.state = "main left game"
		if U.last then U.last.Text, U.last.TextColor3 = "Main left — closing game", P.warn end
		F.save(true)
		F.stop_moving()
		task.delay(0.35, function()
			pcall(function() game:Shutdown() end)
			task.delay(3, function() S.leaving = false end)
		end)
	end

	function F.watch_main_left()
		if not LEAVE_WHEN_MAIN_LEAVES or S.leaving or S.dead or me.UserId == MAIN_ID or not S.main_seen then
			S.main_gone_since = nil
			return
		end
		if F.main_player() then
			S.main_gone_since = nil
			return
		end
		S.main_gone_since = S.main_gone_since or os.clock()
		if os.clock() - S.main_gone_since >= 1.25 then
			F.leave_game()
		end
	end

	function F.refresh()
		if S.dead then return end
		local mp = F.main_player()
		if mp then S.main_seen = true end
		F.watch_main_left()
		U.dot.BackgroundColor3 = mp and P.ok or P.warn
		U.main.Text, U.main.TextColor3 = mp and mp.DisplayName or "Not in server", mp and P.text or P.warn
		U.mode.Text = (cfg.mode == "stay" and "staying" or tostring(S.state)) .. "  (" .. cfg.dist .. " studs)"
		U.mode_label.Text = cfg.mode == "follow" and "Stay" or "Follow"
	end
	function F.set_minimised(v)
		cfg.minimised = v and true or false
		tween(U.win, 0.16, { Size = UDim2.fromOffset(K.W, cfg.minimised and K.BAR_H or K.H) })
		F.save()
	end
	function F.set_mode(m)
		cfg.mode = m
		F.stop_moving(); F.save(); F.refresh()
	end
	function F.say(text)
		if S.dead then return end
		text = tostring(text)
		if U.last then
			U.last.Text = text:gsub("^%[music%]%s*", ""):gsub("^%[alt%]%s*", "")
			local low = text:lower()
			U.last.TextColor3 = (low:find("error", 1, true) or low:find("filtered", 1, true) or low:find("only ", 1, true) or low:find("offline", 1, true) or low:find("isn't running", 1, true)) and P.warn or P.text
		end
		if not REPLY_IN_CHAT then return end
		pcall(function()
			if TextChatService.ChatVersion == Enum.ChatVersion.TextChatService then
				local ch = TextChatService:FindFirstChild("TextChannels")
				ch = ch and ch:FindFirstChild("RBXGeneral")
				if ch then ch:SendAsync(text) end
			else
				local ev = game:GetService("ReplicatedStorage"):FindFirstChild("DefaultChatSystemChatEvents")
				ev = ev and ev:FindFirstChild("SayMessageRequest")
				if ev then ev:FireServer(text, "All") end
			end
		end)
	end

	function F.stop_moving()
		if not S.moving then return end
		S.moving = false
		local hrp, hum = F.my_root()
		if hrp and hum then pcall(hum.MoveTo, hum, hrp.Position) end
	end
	function F.come()
		local tr = F.main_root()
		local hrp = F.my_root()
		if not (tr and hrp) then S.state = "main not here"; F.refresh(); return end
		local goal = F.goal(tr)
		hrp.CFrame = CFrame.lookAt(goal, Vector3.new(tr.Position.X, goal.Y, tr.Position.Z))
		S.moving = false
	end
	function F.step()
		F.watch_main_left()
		if cfg.mode ~= "follow" then S.state = "staying"; F.stop_moving(); return end
		local tr, mp = F.main_root()
		local hrp, hum = F.my_root()
		if not tr then S.state = mp and "main respawning" or "main not here"; F.stop_moving(); return end
		if not (hrp and hum) or hum.Health <= 0 then S.state = "respawning"; return end
		local goal = F.goal(tr)
		local flat = Vector3.new(goal.X - hrp.Position.X, 0, goal.Z - hrp.Position.Z).Magnitude
		local dy = math.abs(goal.Y - hrp.Position.Y)
		if flat > K.FAR or (dy > 15 and flat > 8) then
			F.come()
			S.state = "catching up"
			return
		end
		if flat > K.CLOSE then
			if hum.Sit then hum.Sit = false end
			hum:MoveTo(goal)
			local th = mp.Character:FindFirstChildOfClass("Humanoid")
			if th and th:GetState() == Enum.HumanoidStateType.Jumping and goal.Y - hrp.Position.Y > 2 then hum.Jump = true end
			S.moving, S.state = true, "following"
		else
			F.stop_moving()
			S.state = "next to main"
		end
	end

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
		if not http_request then return nil, "this executor has no request()" end
		if not F.server_info() then return nil, "music server isn't running" end
		local ok, res = pcall(http_request, {
			Url = S.url .. path, Method = method,
			Headers = { ["Content-Type"] = "application/json", ["X-API-Key"] = S.key },
			Body = body and HttpService:JSONEncode(body) or nil,
		})
		if not ok or type(res) ~= "table" or not res.StatusCode or res.StatusCode == 0 then return nil, "music server is offline" end
		if res.StatusCode == 401 then S.key, S.url = nil, nil; return nil, "bad server key, restart the server" end
		local dok, data = pcall(HttpService.JSONDecode, HttpService, res.Body or "")
		if not dok or type(data) ~= "table" then return nil, "bad reply from server" end
		if data.ok == false then return nil, tostring(data.error or "failed") end
		return data
	end
	local function m_now(data)
		local now = data and data.music and data.music.now
		return now and tostring(now.title) or nil
	end
	local music_ops = {
		skip = function() local d, e = F.http("POST", "/music", { op = "skip" }); return d and "Skipped" or e end,
		stop = function() local d, e = F.http("POST", "/music", { op = "stop" }); return d and "Stopped and cleared the queue" or e end,
		pause = function() local d, e = F.http("POST", "/music", { op = "pause", value = true }); return d and "Paused" or e end,
		resume = function() local d, e = F.http("POST", "/music", { op = "pause", value = false }); return d and "Resumed" or e end,
		np = function()
			local d, e = F.http("GET", "/status")
			if not d then return e end
			local t = m_now(d)
			local auto = d.music.now and d.music.now.by == "autoplay"
			return t and ("Now playing: " .. t .. (auto and " (autoplay)" or "") .. (d.music.paused and " (paused)" or "")) or "Nothing is playing"
		end,
		queue = function()
			local d, e = F.http("GET", "/status")
			if not d then return e end
			local q, names = d.music and d.music.queue or {}, {}
			for i = 1, math.min(#q, 3) do names[i] = i .. ". " .. tostring(q[i].title) end
			if #names == 0 then return "Queue is empty" end
			return "Up next: " .. table.concat(names, "  ") .. ((d.music.count or 0) > 3 and ("  +" .. (d.music.count - 3) .. " more") or "")
		end,
		vol = function(arg)
			local n = tonumber(arg)
			if not n then return "Use /music vol 0-10" end
			local d, e = F.http("POST", "/music", { op = "volume", value = math.clamp(n, 0, 10) / 10 })
			return d and ("Volume " .. math.clamp(math.floor(n + 0.5), 0, 10) .. "/10") or e
		end,
	}
	music_ops.auto = function(arg)
		arg = (arg or ""):lower()
		local value
		if arg == "on" or arg == "" then value = true elseif arg == "off" then value = false else return "Use /music auto on or /music auto off" end
		local d, e = F.http("POST", "/music", { op = "auto", value = value })
		return d and (value and "Autoplay on: music keeps going when nobody requests a song" or "Autoplay off") or e
	end
	music_ops.volume, music_ops.nowplaying, music_ops.unpause, music_ops.q = music_ops.vol, music_ops.np, music_ops.resume, music_ops.queue
	local ALIAS = { volume = "vol", nowplaying = "np", unpause = "resume", q = "queue" }
	function F.music(arg, user_id)
		user_id = user_id or MAIN_ID
		local is_main = user_id == MAIN_ID
		local plr = Players:GetPlayerByUserId(user_id)
		local who = plr and plr.DisplayName or "someone"
		arg = (arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
		local sub, rest = arg:match("^(%S*)%s*(.*)$")
		sub = (sub or ""):lower()
		sub = ALIAS[sub] or sub
		if not is_main then
			local last = S.cool[user_id]
			if last and os.clock() - last < COOLDOWN then return end
			S.cool[user_id] = os.clock()
		end
		if arg == "" or sub == "help" then
			F.say("[music] " .. (MUSIC_FOR_EVERYONE and "Anyone can type" or "Commands") .. ": /music <song name>, skip, pause, resume, np, queue, stop, vol 0-10, auto on/off")
			return
		end
		if arg:find("##", 1, true) then
			F.say("[music] " .. who .. ", Roblox filtered that. Type the song name instead of a link.")
			return
		end
		if not is_main and music_ops[sub] and MAIN_ONLY_MUSIC[sub] then
			local mp = F.main_player()
			F.say("[music] Only " .. (mp and mp.DisplayName or "the host") .. " can use /music " .. sub)
			return
		end
		U.last.Text = who .. ": /music " .. arg
		task.spawn(function()
			local reply
			local op = music_ops[sub]
			if op then
				reply = op(rest)
				if reply and not is_main then reply = reply .. " (" .. who .. ")" end
			else
				local by = plr and plr.Name or tostring(user_id)
				if not is_main and MAX_PER_PLAYER > 0 then
					local d = F.http("GET", "/status")
					local mine = 0
					for _, q in ipairs(d and d.music and d.music.queue or {}) do if q.by == by then mine += 1 end end
					if mine >= MAX_PER_PLAYER then
						if not S.dead then F.say("[music] " .. who .. ", you already have " .. mine .. " songs waiting. Try again after one plays.") end
						return
					end
				end
				local d, e = F.http("POST", "/music", { op = "add", url = arg, by = by })
				if d then
					local n = d.music and d.music.count or 0
					reply = (m_now(d) and n > 0) and ("Queued for " .. who .. ": " .. arg .. " (#" .. n .. ")") or ("Playing for " .. who .. ": " .. arg)
				else
					reply = e
				end
			end
			if reply and not S.dead then F.say("[music] " .. tostring(reply)) end
		end)
	end

	local commands = {
		follow = function() F.set_mode("follow") end,
		stay = function() F.set_mode("stay") end,
		come = function() F.come() end,
		dist = function(arg)
			local n = tonumber(arg)
			if n then cfg.dist = math.clamp(math.floor(n), 2, 20); F.save() end
		end,
		sit = function() F.set_mode("stay"); local _, hum = F.my_root(); if hum then hum.Sit = true end end,
		jump = function() local _, hum = F.my_root(); if hum then hum.Jump = true end end,
		dance = function()
			local _, hum = F.my_root()
			if not (hum and pcall(hum.PlayEmote, hum, "dance")) then F.say("/e dance") end
		end,
		reset = function() local _, hum = F.my_root(); if hum then hum.Health = 0 end end,
		status = function() F.say("[alt] " .. (cfg.mode == "stay" and "staying" or S.state) .. ", " .. cfg.dist .. " studs") end,
	}
	function F.on_chat(user_id, text, msg_id)
		user_id = tonumber(user_id) or 0
		if type(text) ~= "string" or user_id <= 0 or user_id == me.UserId then return end
		text = text:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", "\""):gsub("&apos;", "'"):gsub("&amp;", "&")
		text = text:gsub("^%s+", ""):gsub("%s+$", "")
		if text == "" then return end
		local key, now = user_id .. "\0" .. text, os.clock()
		if S.seen[key] and now - S.seen[key] < 2 then return end
		if S.seen_n > 500 then S.seen, S.seen_n = {}, 0 end
		S.seen[key], S.seen_n = now, S.seen_n + 1
		local word, rest = text:match("^[/!;%.%-]%s*(%a+)%s*(.-)$")
		word = word and word:lower()
		local margs = (word == "music" or word == "play" or word == "song") and rest or nil
		if margs then
			if user_id ~= MAIN_ID and not MUSIC_FOR_EVERYONE then return end
			local ok, e = pcall(F.music, margs, user_id)
			if not ok then warn("[EmmaAlt] music:", e) end
			return
		end
		if user_id ~= MAIN_ID then return end
		if text:sub(1, #K.PREFIX) ~= K.PREFIX then return end
		local cmd, arg = text:sub(#K.PREFIX + 1):match("^(%S+)%s*(.*)$")
		local fn = cmd and commands[cmd:lower()]
		if not fn then return end
		U.last.Text = text
		local ok, e = pcall(fn, arg)
		if not ok then warn("[EmmaAlt] command:", e) end
		F.refresh()
	end
	pcall(function()
		track(TextChatService.MessageReceived:Connect(function(m)
			local src = m.TextSource
			if src and m.Status ~= Enum.TextChatMessageStatus.Sending then F.on_chat(src.UserId, m.Text, m.MessageId) end
		end))
	end)
	local function hook(plr)
		if plr == me then return end
		pcall(function() track(plr.Chatted:Connect(function(text) F.on_chat(plr.UserId, text) end)) end)
	end
	for _, plr in ipairs(Players:GetPlayers()) do hook(plr) end
	track(Players.PlayerAdded:Connect(hook))
	track(Players.PlayerAdded:Connect(function(plr)
		if plr.UserId == MAIN_ID then S.main_seen = true end
		F.refresh()
	end))
	track(Players.PlayerRemoving:Connect(function(plr)
		if LEAVE_WHEN_MAIN_LEAVES and plr.UserId == MAIN_ID and S.main_seen and me.UserId ~= MAIN_ID then
			F.leave_game()
		end
		task.defer(F.refresh)
	end))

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
	pcall(function()
		local vu = game:GetService("VirtualUser")
		track(me.Idled:Connect(function()
			pcall(function() vu:CaptureController(); vu:ClickButton2(Vector2.new()) end)
		end))
	end)
	local acc = 0
	track(RunService.Heartbeat:Connect(function(dt)
		if S.dead then return end
		acc += dt
		if acc >= K.STEP then
			acc = 0
			local ok, e = pcall(F.step)
			if not ok then S.state = "step error"; warn("[EmmaAlt] step:", e) end
			F.refresh()
		end
		if S.dirty and os.clock() - S.last_save > 1 then F.save(true) end
	end))

	function F.destroy()
		if S.dead then return end
		F.save(true)
		F.stop_moving()
		S.dead = true
		for _, c in ipairs(S.conns) do pcall(function() c:Disconnect() end) end
		S.conns = {}
		tween(U.win, 0.12, { BackgroundTransparency = 1 })
		task.delay(0.13, function() pcall(screen.Destroy, screen) end)
		if env.EmmaAlt == F.api then env.EmmaAlt = nil end
	end
	F.api = {
		version = 1, main_id = MAIN_ID, set_mode = F.set_mode, come = F.come, command = function(text) F.on_chat(MAIN_ID, text) end,
		state = function() return { mode = cfg.mode, dist = cfg.dist, state = S.state, main_here = F.main_player() ~= nil, dead = S.dead } end,
		gui = function() return screen end, destroy = F.destroy,
	}
	env.EmmaAlt = F.api

	if me.UserId == MAIN_ID then
		U.hint.Text = "Wrong Roblox account — this is your main (" .. tostring(me.UserId) .. "). Run emma.lua on the alt."
		U.hint.TextColor3 = P.warn
	elseif LEAVE_WHEN_MAIN_LEAVES then
		U.hint.Text = "Auto-quit when main leaves the game"
	end
	if F.main_player() then S.main_seen = true end
	F.refresh()
end)()
