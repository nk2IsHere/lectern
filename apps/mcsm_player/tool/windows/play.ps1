# tool\windows\play.ps1 [-BuildOnly] [mcsm_player args…]: the Windows play.sh.
# Builds the release player from this checkout in its own build mirror
# ($MCSM_DATA\work\mcsm-windows) and plays episode 1 (the ep101 slice). Extra
# args pass through as for tool/play.sh (macOS), which lists them.
#
#   powershell -ExecutionPolicy Bypass -File apps\mcsm_player\tool\windows\play.ps1
#
# Reads <repo>\.env like tools/toolchain/env.sh: MCSM_DATA (default
# <repo>\data), MCSM_FLUTTER (default <repo>\data\flutter, 3.47.7; else the
# `flutter` on PATH), MCSM_LOCAL_ENGINE (unset: the patched engine when
# fetched or built, `off`: Flutter's stock engine, a path: that engine\src)
# and MCSM_LOCAL_ENGINE_NAME. MCSM_BACKGROUND=1 runs unattended (small window
# in a corner, never activates); MCSM_LOG_FILE=<file> sends the app's output
# there (a GUI program has no console).
param(
  [switch] $BuildOnly,
  [Parameter(ValueFromRemainingArguments = $true)] [string[]] $PlayerArgs = @()
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\..')).Path
$envFile = Join-Path $repo '.env'
if (Test-Path $envFile) {
  foreach ($line in Get-Content $envFile) {
    $l = $line.Trim()
    if ($l.StartsWith('export ')) { $l = $l.Substring(7).Trim() }
    if ($l -match '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$') {
      $v = $Matches[2].Trim().Trim('"').Trim("'")
      if (-not [Environment]::GetEnvironmentVariable($Matches[1])) {
        [Environment]::SetEnvironmentVariable($Matches[1], $v)
      }
    }
  }
}
$data = $env:MCSM_DATA
if (-not $data) { $data = Join-Path $repo 'data' }
elseif (-not [IO.Path]::IsPathRooted($data)) { $data = Join-Path $repo $data }
$env:MCSM_DATA = $data
$flutterHome = $env:MCSM_FLUTTER
if (-not $flutterHome) { $flutterHome = Join-Path $repo 'data\flutter' }
if (Test-Path (Join-Path $flutterHome 'bin\flutter.bat')) {
  $env:PATH = (Join-Path $flutterHome 'bin') + ';' + $env:PATH
}
if (-not $env:PUB_CACHE) { $env:PUB_CACHE = Join-Path $data 'pub-cache' }

# The patched engine (third_party/flutter_engine/README.md): fetched into
# $MCSM_DATA\engine\windows-<cpu>\src or built into $MCSM_DATA\engine\flutter.
$arm64 = $env:PROCESSOR_ARCHITECTURE -eq 'ARM64'
$target = if ($arm64) { 'windows-arm64' } else { 'windows-x64' }
$outName = $env:MCSM_LOCAL_ENGINE_NAME
if (-not $outName) { $outName = if ($arm64) { 'host_release_arm64' } else { 'host_release' } }
$engine = $env:MCSM_LOCAL_ENGINE
if ($null -eq $engine) {
  foreach ($c in @((Join-Path $data "engine\$target\src"), (Join-Path $data 'engine\flutter\engine\src'))) {
    if ((Test-Path "$c\out\$outName\flutter_patched_sdk_product") -and (Test-Path "$c\out\$outName\flutter_windows.dll")) {
      $engine = $c; break
    }
  }
} elseif ($engine -eq 'off') { $engine = '' }
$engineArgs = @()
$desc = 'stock Flutter engine'
if ($engine) {
  $engineArgs = @("--local-engine-src-path=$engine", "--local-engine=$outName", "--local-engine-host=$outName")
  $desc = "patched engine $outName ($engine)"
}

# The build mirror (as tools/toolchain/sync.sh): pure-Dart workspace members
# lose `resolution: workspace` so the app can path-depend on them.
$work = $env:MCSM_SYNC_WORK
if (-not $work) { $work = Join-Path $data 'work\mcsm-windows' }
$dirs = @('packages\mcsm_chore', 'packages\mcsm_runtime', 'packages\mcsm_math', 'packages\mcsm_kept', 'packages\mcsm_lua',
  'packages\mcsm_lua_native', 'packages\mcsm_flow', 'packages\mcsm_game', 'packages\mcsm_slice_scene',
  'packages\mcsm_audio', 'packages\mcsm_audio_out', 'packages\mcsm_cargo', 'packages\mcsm_enlighten', 'packages\mcsm_pad', 'packages\mcsm_look',
  'packages\mcsm_look_scene', 'packages\mcsm_render', 'packages\mcsm_particles', 'packages\mcsm_jobs', 'packages\mcsm_paths', 'packages\mcsm_snap', 'apps\mcsm_shadow',
  'third_party\flutter_scene', 'third_party\flutter_gpu', 'apps\mcsm_player')
$resolve = $false
foreach ($d in $dirs) {
  $from = Join-Path $repo $d
  if (-not (Test-Path $from)) { continue }
  $to = Join-Path $work $d
  # /MIR keeps the mirror equal to the checkout, except what the build makes
  # (build, .dart_tool, the pub lock, the runner's ephemeral dir) and the hook
  # outputs it keeps. /XJ: never into a link. windows\flutter\ephemeral\
  # .plugin_symlinks links to the plugins in the pub cache, and a purge
  # through it emptied flutter_soloud's package there.
  robocopy $from $to /MIR /XJ /NFL /NDL /NJH /NJS /NP /R:1 /W:1 `
    /XD build .dart_tool flutter_scene_generated ephemeral `
    /XF pubspec.lock pubspec.yaml .flutter-plugins-dependencies | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "robocopy $d failed ($LASTEXITCODE)" }
  $spec = Join-Path $from 'pubspec.yaml'
  if (Test-Path $spec) {
    $text = ((Get-Content -Raw $spec) -replace '(?m)^resolution: workspace\r?\n', '')
    $dest = Join-Path $to 'pubspec.yaml'
    if (-not (Test-Path $dest) -or (Get-Content -Raw $dest) -ne $text) {
      [IO.File]::WriteAllText($dest, $text)
      $resolve = $true
    }
  }
  # flutter_scene_generated: the repo's .gitignore files only (the hooks
  # write the rest and must keep it).
  $gen = Join-Path $from 'flutter_scene_generated'
  if (Test-Path $gen) {
    robocopy $gen (Join-Path $to 'flutter_scene_generated') .gitignore /S /NFL /NDL /NJH /NJS /NP | Out-Null
  }
}
$app = Join-Path $work 'apps\mcsm_player'
if ($resolve -or -not (Test-Path (Join-Path $app '.dart_tool\package_config.json'))) {
  Push-Location $app
  cmd /c "flutter pub get 2>&1"
  if ($LASTEXITCODE) { throw 'flutter pub get failed' }
  Pop-Location
}

Write-Host "mcsm: building on the $desc"
$log = Join-Path $work 'build-windows.log'
# Through cmd: PowerShell 5 turns a native program's stderr lines into
# error records (and stops the script on the first one).
Push-Location $app
cmd /c "flutter build windows --release $($engineArgs -join ' ') > `"$log`" 2>&1"
$code = $LASTEXITCODE
Pop-Location
if ($code) {
  Get-Content $log -Tail 40
  throw 'flutter build windows failed'
}
$cpu = if ($arm64) { 'arm64' } else { 'x64' }
$exe = Join-Path $app "build\windows\$cpu\runner\Release\mcsm_player.exe"
Write-Host "mcsm: built $exe"
if ($BuildOnly) { exit 0 }
$slice = Join-Path $data 'converted\s1\slices\ep101'
$routes = Join-Path $repo 'apps\mcsm_player\tool\routes'
$quoted = (@("--slice=$slice", "--routes=$routes") + $PlayerArgs) | ForEach-Object { '"' + $_ + '"' }
$p = Start-Process $exe -PassThru -ArgumentList $quoted
$p.WaitForExit()
exit $p.ExitCode
