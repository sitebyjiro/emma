(function()
	local MAIN_ID = 11454073490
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
