# Emma alt (Roblox + Lavalink music)

Single-user setup: alt follows your main, `/music` plays through VB-CABLE into voice chat.

## Loadscript (one loader — main or alt)

Edit **`MAIN_ID`** once in [config.lua](config.lua) (your main’s Roblox user ID). Run the **same** loader on both accounts:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/sitebyjiro/emma/main/emma.lua"))()
```

- **Main** → loads `pulse_hub.lua`
- **Alt** → loads `emma_alt.lua`

The share zip is **server only** (bat + Python + Lavalink config). Lua always comes from GitHub loadstring above.

## Music (still needs this PC once)

The script talks to **localhost** for music. On the alt PC:

1. Copy `lavalink.example.json` → `lavalink.json` **or** `pulse.env.example` → `pulse.env` (gitignored) with your Lavalink host/password.
2. Run **`start_pulse_server.bat`** (installs Python deps, copies scripts to Volt workspace, starts the server).
3. Alt Roblox mic = **CABLE Output** (unmuted); music goes to **CABLE Input**.

## Commands

- Main: `!follow` `!stay` `!come` `!dist <n>` …
- Music: `/music song name`, `/music skip|stop|pause|resume|np|queue|vol 0-10`

No `/music` without the local server + CABLE.