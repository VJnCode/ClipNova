@echo off
title ClipNova (keep this window open while you use it)
set PYTHONIOENCODING=utf-8
cd /d "%~dp0"

rem ---- One window with tabs: ClipNova, Ollama and ngrok open as tabs of one Windows Terminal window named
rem "ClipNova". Without Windows Terminal, each one opens in its own window as before.
set "TABS="
if /i "%~1"=="tab" set "TABS=1"
if not defined TABS (
  where wt >nul 2>&1
  if not errorlevel 1 (
    wt -w ClipNova new-tab --title ClipNova -d "%~dp0." cmd /c call "Start ClipNova.bat" tab
    if not errorlevel 1 exit /b
  )
)

rem First time on this PC: install everything by itself, then carry on and start.
if not exist ".venv\Scripts\python.exe" (
  echo ClipNova isn't installed on this PC yet: setting it up first ^(a few minutes, only once^)...
  call "%~dp0setup.bat" auto
  if not exist ".venv\Scripts\python.exe" (
    echo Setup didn't finish. Fix the problem above, then double-click Start ClipNova.bat again.
    pause & exit /b 1
  )
  title ClipNova ^(keep this window open while you use it^)
)
set "PY=.venv\Scripts\python.exe"

rem ---- Settings from .env: the port (8766 by default) and the online address, if there is one
set "PORT=8766"
set "NGROK_DOMAIN="
set "NGROK_TOKEN="
set "NGROK_ENDPOINT="
set "ONLINE="
if exist ".env" for /f "usebackq tokens=1,* delims==" %%A in (".env") do (
  rem the older PEAKCUT_ names still count
  if /i "%%A"=="CLIPNOVA_PORT" set "PORT=%%B"
  if /i "%%A"=="PEAKCUT_PORT" set "PORT=%%B"
  if /i "%%A"=="CLIPNOVA_NGROK_DOMAIN" set "NGROK_DOMAIN=%%B"
  if /i "%%A"=="PEAKCUT_NGROK_DOMAIN" set "NGROK_DOMAIN=%%B"
  if /i "%%A"=="CLIPNOVA_NGROK_TOKEN" set "NGROK_TOKEN=%%B"
  if /i "%%A"=="PEAKCUT_NGROK_TOKEN" set "NGROK_TOKEN=%%B"
  if /i "%%A"=="CLIPNOVA_NGROK_ENDPOINT" set "NGROK_ENDPOINT=%%B"
  if /i "%%A"=="CLIPNOVA_ONLINE" set "ONLINE=%%B"
  if /i "%%A"=="PEAKCUT_ONLINE" set "ONLINE=%%B"
)

rem ffmpeg from WinGet is not always on PATH in an older window: add it.
for /d %%D in ("%LOCALAPPDATA%\Microsoft\WinGet\Packages\Gyan.FFmpeg*") do (
  for /r "%%D" %%F in (ffmpeg.exe) do if exist "%%F" set "PATH=%%~dpF;%PATH%"
)

set "LOCAL_URL=http://127.0.0.1:%PORT%"
set "OPEN_URL=%LOCAL_URL%/app"
if defined NGROK_DOMAIN set "OPEN_URL=https://%NGROK_DOMAIN%/app"

rem Already running? Just open it.
powershell -NoProfile -Command "try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 3 %LOCAL_URL%/api/status | Out-Null; exit 0 } catch { exit 1 }"
if %errorlevel%==0 (
  echo ClipNova is already running.
  if defined NGROK_DOMAIN call :start_tunnel
  echo Opening it...
  start "" "%OPEN_URL%"
  timeout /t 3 >nul
  exit /b
)

rem ---- ClipNova and PeakCut share one data folder: only one of them may run at a time
powershell -NoProfile -Command "try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 3 http://127.0.0.1:8765/api/status | Out-Null; exit 0 } catch { exit 1 }"
if %errorlevel%==0 (
  echo PeakCut is running, and it uses the same videos and clips as ClipNova.
  echo Close the PeakCut window first, then start ClipNova again.
  pause
  exit /b 1
)

rem ---- Ollama (a free AI model on this computer): start it if it is installed and not running yet
set "OLLAMA="
for /f "delims=" %%O in ('where ollama 2^>nul') do if not defined OLLAMA set "OLLAMA=%%O"
if not defined OLLAMA if exist "%LOCALAPPDATA%\Programs\Ollama\ollama.exe" set "OLLAMA=%LOCALAPPDATA%\Programs\Ollama\ollama.exe"
if defined OLLAMA (
  powershell -NoProfile -Command "try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 http://127.0.0.1:11434/api/version | Out-Null; exit 0 } catch { exit 1 }"
  if errorlevel 1 (
    echo Starting Ollama...
    if defined TABS (
      wt -w ClipNova new-tab --title Ollama "%OLLAMA%" serve ; focus-tab -t 0
    ) else (
      start "Ollama" /min "%OLLAMA%" serve
    )
  ) else (
    echo Ollama is already running.
  )
)

rem ---- Online with ngrok: Instagram (and people on other devices) need a public https address.
rem The first time, ClipNova asks once. Answer N and it stays on this computer only (CLIPNOVA_ONLINE=0 in .env).
if not defined NGROK_DOMAIN if /i not "%ONLINE%"=="0" call :setup_online
if not defined NGROK_DOMAIN goto start_app

where ngrok >nul 2>&1
if errorlevel 1 (
  echo ngrok is missing: installing it with winget...
  winget install -e --id Ngrok.Ngrok --accept-source-agreements --accept-package-agreements
  where ngrok >nul 2>&1 || (echo Couldn't install ngrok, so ClipNova starts on this computer only. & set "NGROK_DOMAIN=" & set "OPEN_URL=%LOCAL_URL%/app" & goto start_app)
)

rem Online means sign-in is on: make sure the owner has an email and password before anyone can reach it.
"%PY%" -m studio.admin has-owner
if errorlevel 1 call :setup_owner

rem ClipNova uses the online address for sign-in links and for the links Instagram fetches clips from.
set "CLIPNOVA_PUBLIC_URL=https://%NGROK_DOMAIN%"
set "CLIPNOVA_ACCOUNTS=1"
call :start_tunnel

:start_app
echo Starting ClipNova... the browser opens by itself in a few seconds: %OPEN_URL%
start "" /min powershell -NoProfile -Command "Start-Sleep 6; Start-Process '%OPEN_URL%'"
"%PY%" -m studio.server
echo.
echo ClipNova stopped.
pause
exit /b


rem ======================================================================== the ngrok tunnel
rem Same as typing:  ngrok http 8766 --url https://<your address>
rem If the tunnel is already open (from an earlier start), it is left as it is and not opened twice.
:start_tunnel
rem A small watcher keeps the tunnel open: it checks every 30 seconds and opens it again if it has gone
rem (window closed, computer slept, internet dropped). It closes the tunnel a minute after ClipNova stops.
rem An endpoint saved in ngrok's own settings (ngrok.yml) is started by its name: ngrok start <name>
rem With tabs, ngrok opens as a tab of the ClipNova window instead of a window of its own.
set "TABARG="
if defined TABS set "TABARG=-Tabs"
start "" /min powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0ngrok-watch.ps1" -Domain "%NGROK_DOMAIN%" -Port %PORT% -Endpoint "%NGROK_ENDPOINT%" -Token "%NGROK_TOKEN%" %TABARG%
echo Online at https://%NGROK_DOMAIN% ^(through ngrok; it is opened again by itself if it drops^)
exit /b


rem ======================================================================== first-time questions
:setup_online
echo.
echo  Put ClipNova online with ngrok?
echo  Needed to connect Instagram and post Reels. It also lets you open ClipNova on your phone.
echo  Sign-in is switched on with it, so only you can use it.
choice /c YN /m "  Set it up now"
if errorlevel 2 (
  >> ".env" echo.
  >> ".env" echo CLIPNOVA_ONLINE=0
  echo  OK, ClipNova stays on this computer. To change this later, remove CLIPNOVA_ONLINE=0 from .env.
  exit /b
)
echo.
echo  1. Sign up free at https://dashboard.ngrok.com/signup
echo  2. Copy your Authtoken from https://dashboard.ngrok.com/get-started/your-authtoken
start "" "https://dashboard.ngrok.com/get-started/your-authtoken"
set /p "NGROK_TOKEN=  Paste the Authtoken here and press Enter: "
echo  3. Copy your free fixed address from https://dashboard.ngrok.com/domains  ^(like something.ngrok-free.app^)
start "" "https://dashboard.ngrok.com/domains"
set /p "NGROK_DOMAIN=  Paste the address here and press Enter: "
if not defined NGROK_DOMAIN (echo  No address given: staying on this computer for now. & exit /b)
set "NGROK_DOMAIN=%NGROK_DOMAIN:https://=%"
set "NGROK_DOMAIN=%NGROK_DOMAIN:http://=%"
set "NGROK_DOMAIN=%NGROK_DOMAIN:/=%"
set "NGROK_DOMAIN=%NGROK_DOMAIN: =%"
if defined NGROK_TOKEN set "NGROK_TOKEN=%NGROK_TOKEN: =%"
if not defined NGROK_DOMAIN (echo  No address given: staying on this computer for now. & exit /b)
>> ".env" echo.
>> ".env" echo # Online through ngrok ^(Start ClipNova.bat opens the tunnel^). Sign-in is on, new sign-ups are closed.
>> ".env" echo CLIPNOVA_NGROK_DOMAIN=%NGROK_DOMAIN%
if defined NGROK_TOKEN >> ".env" echo CLIPNOVA_NGROK_TOKEN=%NGROK_TOKEN%
>> ".env" echo CLIPNOVA_ACCOUNTS=1
>> ".env" echo CLIPNOVA_SIGNUPS=0
set "OPEN_URL=https://%NGROK_DOMAIN%/app"
echo.
echo  Saved. In Meta's dashboard, use this as the Instagram Redirect URL:
echo      https://%NGROK_DOMAIN%/oauth/instagram/callback
echo.
exit /b

:setup_owner
echo.
echo  Sign-in is on now. Your clips and settings stay yours: give your account an email and a password.
:ask_email
set "OWNER_EMAIL="
set /p "OWNER_EMAIL=  Your email: "
if "%OWNER_EMAIL%"=="" goto ask_email
"%PY%" -m studio.admin owner "%OWNER_EMAIL%"
if errorlevel 1 goto ask_email
echo.
exit /b
