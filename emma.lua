(function()
	local REPO = "https://raw.githubusercontent.com/sitebyjiro/emma/main/"

	if not game:IsLoaded() then game.Loaded:Wait() end
	local Players = game:GetService("Players")
	while not Players.LocalPlayer do task.wait() end
	local me = Players.LocalPlayer

	local env = (getgenv and getgenv()) or _G

	local http_get = (type(game.HttpGet) == "function" and function(url)
		return game:HttpGet(url)
	end) or nil
	local http_request = (type(request) == "function" and request)
		or (type(http_request) == "function" and http_request)
		or (syn and syn.request)
		or (http and http.request)

	local function fetch(name)
		local url = REPO .. name
		if http_request then
			local ok, res = pcall(http_request, { Url = url, Method = "GET" })
			if ok and type(res) == "table" and res.Body and res.Body ~= "" then
				return res.Body
			end
		end
		if http_get then
			local ok, body = pcall(http_get, url)
			if ok and type(body) == "string" and body ~= "" then
				return body
			end
		end
		if readfile and isfile and isfile(name) then
			return readfile(name)
		end
		error("[emma] Cannot download " .. name .. " (need request(), HttpGet, or local file)")
	end

	local function load_module(name)
		local src = fetch(name)
		local fn, err = loadstring(src, name)
		if not fn then
			error("[emma] " .. tostring(err))
		end
		return fn()
	end

	local cfg = load_module("config.lua")
	local MAIN_ID = tonumber(cfg and cfg.MAIN_ID)
	if not MAIN_ID or MAIN_ID <= 0 then
		error("[emma] config.lua MAIN_ID is invalid")
	end

	env.EmmaMainId = MAIN_ID

	local on_main = me.UserId == MAIN_ID
	local script = on_main and "pulse_hub.lua" or "emma_alt.lua"

	print(string.format("[emma] account=%s MAIN_ID=%s -> %s", tostring(me.UserId), tostring(MAIN_ID), script))

	local fn, err = loadstring(fetch(script), script)
	if not fn then
		error("[emma] " .. tostring(err))
	end
	fn()
end)()