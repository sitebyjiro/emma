-- Emma loader: run this once. Uses MAIN_ID to load pulse_hub (main) or emma_alt (alt).
-- Volt: execute emma.lua  |  loadstring: see README.md
(function()
	local MAIN_ID = 11830291345 -- your main Roblox user ID (profile URL number)
	local REPO = "https://raw.githubusercontent.com/sitebyjiro/emma/main/"

	if not game:IsLoaded() then game.Loaded:Wait() end
	local Players = game:GetService("Players")
	while not Players.LocalPlayer do task.wait() end
	local me = Players.LocalPlayer

	local env = (getgenv and getgenv()) or _G
	env.EmmaMainId = MAIN_ID

	local http_get = (type(game.HttpGet) == "function" and function(url)
		return game:HttpGet(url)
	end) or nil
	local http_request = (type(request) == "function" and request)
		or (type(http_request) == "function" and http_request)
		or (syn and syn.request)
		or (http and http.request)

	local function fetch(name)
		if readfile and isfile and isfile(name) then
			return readfile(name)
		end
		local url = REPO .. name
		if http_request then
			local ok, res = pcall(http_request, { Url = url, Method = "GET" })
			if ok and type(res) == "table" and res.Body and res.Body ~= "" then
				return res.Body
			end
		end
		if http_get then
			return http_get(url)
		end
		error("[emma] Cannot download " .. name .. " (need readfile, request(), or HttpGet)")
	end

	local script = (me.UserId == MAIN_ID) and "pulse_hub.lua" or "emma_alt.lua"
	if me.UserId == MAIN_ID then
		print("[emma] Main account → pulse_hub")
	else
		print("[emma] Alt account → emma_alt (main id " .. tostring(MAIN_ID) .. ")")
	end

	local src = fetch(script)
	local fn, err = loadstring(src, script)
	if not fn then
		error("[emma] " .. tostring(err))
	end
	fn()
end)()