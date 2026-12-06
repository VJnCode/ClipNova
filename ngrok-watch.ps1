# Keeps ClipNova online: checks the ngrok tunnel every 30 seconds and opens it again when it has gone
# (the ngrok window was closed, the computer slept, the internet dropped). Started by Start ClipNova.bat.
# It stops by itself, and closes the tunnel, a minute after ClipNova stops.
param(
  [Parameter(Mandatory)] [string] $Domain,     # the online address, without https://
  [int] $Port = 8766,
  [string] $Endpoint = "",                     # a name saved in ngrok's own settings: ngrok start <name>
  [string] $Token = "",
  [switch] $Tabs                               # open ngrok as a tab of the "ClipNova" Windows Terminal window
)

# Only one watcher at a time: the newest one takes over (it has this start's settings, such as tabs).
# The tunnel itself is left open; this watcher just keeps an eye on it from now on.
$lock = Join-Path $env:TEMP "clipnova-ngrok-watch.pid"
if (Test-Path $lock) {
  $old = Get-Content $lock -ErrorAction SilentlyContinue
  if ($old -and $old -ne $PID) {
    $p = Get-CimInstance Win32_Process -Filter "ProcessId=$old" -ErrorAction SilentlyContinue
    if ($p -and $p.CommandLine -match 'ngrok-watch') { Stop-Process -Id $old -Force -ErrorAction SilentlyContinue }
  }
}
Set-Content $lock $PID

function Test-Tunnel {
  try {
    $t = (Invoke-RestMethod http://127.0.0.1:4040/api/tunnels -TimeoutSec 3).tunnels
    return [bool]($t | Where-Object { $_.public_url -eq "https://$Domain" })
  } catch { return $false }
}

function Test-ClipNova {
  try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 5 "http://127.0.0.1:$Port/healthz" | Out-Null; return $true }
  catch { return $false }
}

function Start-Tunnel {
  # A stuck ngrok holds the address, so a new one could not take it: close the old one first.
  Get-Process ngrok -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep 2
  if ($Endpoint) { $a = @("start", $Endpoint) } else { $a = @("http", "$Port", "--url=https://$Domain") }
  if ($Token) { $a += "--authtoken=$Token" }
  if ($Tabs -and (Get-Command wt -ErrorAction SilentlyContinue)) {
    # a new tab named ngrok, then back to the ClipNova tab (the first one)
    Start-Process wt -ArgumentList (@("-w", "ClipNova", "new-tab", "--title", "ngrok", "ngrok") + $a + @(";", "focus-tab", "-t", "0")) | Out-Null
  } else {
    Start-Process ngrok -ArgumentList $a -WindowStyle Minimized | Out-Null
  }
  Add-Content (Join-Path $env:TEMP "clipnova-ngrok-watch.log") "$(Get-Date -Format s) opened the tunnel again"
}

$missing = 0      # checks in a row without the tunnel
$down = 0         # checks in a row without ClipNova
$seenUp = $false
try {
  while ($true) {
    if (Test-ClipNova) { $seenUp = $true; $down = 0 } else { $down++ }
    # ClipNova stopped (or never came up in 5 minutes): close the tunnel and finish.
    if (($seenUp -and $down -ge 2) -or (-not $seenUp -and $down -ge 10)) {
      Get-Process ngrok -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
      break
    }
    if (Test-Tunnel) { $missing = 0 }
    else {
      $missing++
      # ngrok reconnects by itself after a short drop: give it a minute before opening it again.
      if (-not (Get-Process ngrok -ErrorAction SilentlyContinue) -or $missing -ge 2) { Start-Tunnel; $missing = 0 }
    }
    Start-Sleep 30
  }
} finally {
  Remove-Item $lock -ErrorAction SilentlyContinue
}
