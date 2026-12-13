@echo off
REM All-in-one: find Python, install deps, copy scripts to Volt, start pulse_server.py
title Pulse Server (install + run)
cd /d "%~dp0"
setlocal EnableDelayedExpansion
if exist "%~dp0pulse.env" call "%~dp0pulse.env"

echo.
echo === Pulse Server - install if needed, then start ===
echo.

REM --- Find Python ---
set "PY="
py -3 -c "import sys" >nul 2>&1 && set "PY=py -3" && goto :py_ok
py -c "import sys" >nul 2>&1 && set "PY=py" && goto :py_ok
python -c "import sys" >nul 2>&1 && set "PY=python" && goto :py_ok
python3 -c "import sys" >nul 2>&1 && set "PY=python3" && goto :py_ok

if exist "%LocalAppData%\Programs\Python\" (
    for /f "delims=" %%I in ('dir /b /ad /o-n "%LocalAppData%\Programs\Python\Python3*" 2^>nul') do (
        if not defined PY if exist "%LocalAppData%\Programs\Python\%%I\python.exe" (
            "%LocalAppData%\Programs\Python\%%I\python.exe" -c "import sys" >nul 2>&1
            if not errorlevel 1 set "PY=%LocalAppData%\Programs\Python\%%I\python.exe"
        )
    )
)
if not defined PY if exist "%ProgramFiles%\Python313\python.exe" (
    "%ProgramFiles%\Python313\python.exe" -c "import sys" >nul 2>&1 && set "PY=%ProgramFiles%\Python313\python.exe"
)
if not defined PY if exist "%ProgramFiles%\Python312\python.exe" (
    "%ProgramFiles%\Python312\python.exe" -c "import sys" >nul 2>&1 && set "PY=%ProgramFiles%\Python312\python.exe"
)

if not defined PY goto :py_fail
:py_ok
for /f "delims=" %%v in ('!PY! --version 2^>^&1') do echo Found %%v
echo.

REM --- lavalink.json ---
if not exist "%~dp0lavalink.json" (
    if exist "%~dp0lavalink.example.json" (
        copy /y "%~dp0lavalink.example.json" "%~dp0lavalink.json" >nul
        echo Created lavalink.json - edit host/password if needed.
    ) else (
        echo ERROR: lavalink.json is missing. Add it next to this .bat file.
        goto :done_fail
    )
)

REM --- Python packages ---
echo Checking Python packages...
!PY! -c "import sounddevice, numpy" >nul 2>&1
if errorlevel 1 (
    echo Installing sounddevice and numpy...
    !PY! -m pip install --upgrade pip
    !PY! -m pip install -r "%~dp0requirements.txt"
    if errorlevel 1 (
        echo ERROR: pip install failed.
        goto :done_fail
    )
) else (
    echo OK: sounddevice, numpy
)

REM --- ffmpeg ---
where ffmpeg >nul 2>&1
if errorlevel 1 (
    echo WARNING: ffmpeg not on PATH. Music may not play.
    echo Install: winget install Gyan.FFmpeg  ^(then open a new window and run this again^)
) else (
    echo OK: ffmpeg
)

REM --- Volt workspace scripts ---
if not exist "%LOCALAPPDATA%\Volt\workspace\" mkdir "%LOCALAPPDATA%\Volt\workspace\" 2>nul
copy /y "%~dp0emma_alt.lua" "%LOCALAPPDATA%\Volt\workspace\emma_alt.lua" >nul 2>&1
copy /y "%~dp0pulse_hub.lua" "%LOCALAPPDATA%\Volt\workspace\pulse_hub.lua" >nul 2>&1
if exist "%~dp0pulse_alt.lua" copy /y "%~dp0pulse_alt.lua" "%LOCALAPPDATA%\Volt\workspace\pulse_alt.lua" >nul 2>&1
echo Copied .lua scripts to Volt workspace.
echo.
echo Alt mic should be CABLE Output ^(unmuted^). Music goes to CABLE Input.
echo Server: http://127.0.0.1:5055  -  Ctrl+C to stop.
echo.

!PY! "%~dp0pulse_server.py"
goto :done

:py_fail
echo ERROR: Could not run Python.
echo.
echo   1. Install https://www.python.org/downloads/  and check "Add python.exe to PATH"
echo   2. Settings - App execution aliases - turn OFF python.exe / python3.exe
echo   3. Close this window, open a new one, run this .bat again
goto :done_fail

:done_fail
echo.
:done
pause
endlocal