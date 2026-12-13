# Emma alt (Roblox + Lavalink music)

Single-user setup: alt follows your main, `/music` plays through VB-CABLE into voice chat.

## Loadscript (Volt / executor)

Edit `MAIN_ID` in [emma_alt.lua](emma_alt.lua) on GitHub (your main’s Roblox user ID), then:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/sitebyjiro/emma/main/emma_alt.lua"))()
```

If `HttpGet` is blocked, use your executor’s `request()` to fetch the same URL and `loadstring` the body.

## Music (still needs this PC once)

The script talks to **localhost** for music. On the alt PC:

1. Copy `lavalink.example.json` → `lavalink.json` **or** `pulse.env.example` → `pulse.env` (gitignored) with your Lavalink host/password.
2. Run **`start_pulse_server.bat`** (installs Python deps, copies scripts to Volt workspace, starts the server).
3. Alt Roblox mic = **CABLE Output** (unmuted); music goes to **CABLE Input**.

## Commands

- Main: `!follow` `!stay` `!come` `!dist <n>` …
- Music: `/music song name`, `/music skip|stop|pause|resume|np|queue|vol 0-10`

No `/music` without the local server + CABLE.