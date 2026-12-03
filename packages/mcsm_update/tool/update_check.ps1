# Checks an update and a go back on Windows between two releases, as
# update_check.sh does on macOS and Linux. It unpacks the older release's
# zip, serves the newer release's folder on 127.0.0.1 and lets the installed
# player find, download and apply the update through its main menu,
# unattended. The swapped-in player is then sent back to the older version
# through Previous Version.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File update_check.ps1 `
#     -Older <older zip> -Release <newer release folder> -Work <work folder> [-Game <game folder>]
#
# The newer release folder holds its zip and its release.json, signed by
# release-json.sh with --download=http://127.0.0.1:47811. A game folder
# makes the main menu. Each player runs at most five minutes. Prints one line
# per check and exits 1 when one fails.
param(
  [Parameter(Mandatory)] [string] $Older,
  [Parameter(Mandatory)] [string] $Release,
  [Parameter(Mandatory)] [string] $Work,
  [string] $Game = ''
)
$ErrorActionPreference = 'Stop'
$port = 47811
New-Item -ItemType Directory -Force $Work | Out-Null
$Work = (Resolve-Path $Work).Path
$data = Join-Path $Work 'data'
$log = Join-Path $Work 'player.log'
foreach ($d in @('install', 'data\updates', 'data\versions')) {
  $p = Join-Path $Work $d
  if (Test-Path $p) { Remove-Item -Recurse -Force $p }
}
if (Test-Path $log) { Remove-Item $log }
New-Item -ItemType Directory -Force (Join-Path $Work 'install'), $data | Out-Null
if ($Game) { @{ game = $Game } | ConvertTo-Json | Set-Content (Join-Path $data 'settings.json') }
$script:fail = 0
function Check($what, [scriptblock] $test) {
  if (& $test) { "ok: $what" } else { "FAILED: $what"; $script:fail = 1 }
}

Expand-Archive -Path $Older -DestinationPath (Join-Path $Work 'install')
$bundle = (Get-ChildItem -Directory (Join-Path $Work 'install') | Select-Object -First 1).FullName
$exe = (Get-ChildItem -File $bundle -Filter *.exe | Select-Object -First 1).FullName
function Version { (Get-Content (Join-Path $bundle 'data\bundle.json') | ConvertFrom-Json).version }
$from = Version
"installed $from from $(Split-Path -Leaf $Older)"
$to = (Get-Content (Join-Path $Release 'release.json') | ConvertFrom-Json).version

# The newer release's files on 127.0.0.1, served by a job of its own.
$server = Start-Job -ArgumentList $Release, $port -ScriptBlock {
  param($root, $port)
  $l = [System.Net.HttpListener]::new()
  $l.Prefixes.Add("http://127.0.0.1:$port/")
  $l.Start()
  while ($l.IsListening) {
    $c = $l.GetContext()
    $f = Join-Path $root ($c.Request.Url.AbsolutePath.TrimStart('/'))
    if (Test-Path -PathType Leaf $f) {
      $s = [System.IO.File]::OpenRead($f)
      $c.Response.ContentLength64 = $s.Length
      $s.CopyTo($c.Response.OutputStream)
      $s.Close()
    } else {
      $c.Response.StatusCode = 404
    }
    $c.Response.Close()
  }
}

# Runs the installed player with menu presses until it quits for the swap.
function Run($presses) {
  $env:MCSM_DATA = $data
  $env:MCSM_UPDATE_URL = "http://127.0.0.1:$port/release.json"
  $env:MCSM_BACKGROUND = '1'
  $env:MCSM_LOG_FILE = $log
  $env:MCSM_MENU_PRESS_MS = '25000'
  $env:MCSM_MENU_SHOTS = '0'
  $p = Start-Process -FilePath $exe -PassThru -ArgumentList @(
    '--saves=off', '--audio=mute', '--menu', "--menu-press=$presses")
  if (-not $p.WaitForExit(300000)) { Stop-Process -Id $p.Id; "player stopped after 300 s" }
  "player exit $($p.ExitCode) after $presses"
}
# Waits up to 90 s for the started player of $version to log its release, then stops it.
function Started($version) {
  for ($i = 0; $i -lt 45; $i++) {
    if ((Test-Path $log) -and (Select-String -Quiet -SimpleMatch "release $version " $log)) { break }
    Start-Sleep -Seconds 2
  }
  Get-Process | Where-Object { $_.Path -eq $exe } | Stop-Process -Force
  (Test-Path $log) -and (Select-String -Quiet -SimpleMatch "release $version " $log)
}

try {
  Run 'settings,game,update,update'
  Check "the update to $to started the new player" { Started $to }
  Check "the installed bundle is $to" { (Version) -eq $to }
  Check "versions\$from keeps the old bundle" { Test-Path (Join-Path $data "versions\$from") }
  Remove-Item $log
  Run 'settings,game,goBack'
  Check "the go back started $from" { Started $from }
  Check "the installed bundle is $from again" { (Version) -eq $from }
  Check "versions\$to keeps the newer bundle" { Test-Path (Join-Path $data "versions\$to") }
  "the swaps' log: $(Join-Path $data 'updates\self-update.log')"
} finally {
  Stop-Job $server; Remove-Job $server
}
exit $script:fail
