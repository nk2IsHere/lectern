# fetch_engine.ps1 [-Target windows-x64|windows-arm64] [-Archive <file>] is the
# Windows form of fetch_engine.sh. It runs `prismarine engine fetch` of the
# pinned prismarine checkout through the dependency of tools\mcsm, which
# unpacks the engine into
# $MCSM_DATA\engine\<target>\.
# The script reads MCSM_DATA, MCSM_FLUTTER and PUB_CACHE from <repo>\.env as
# play.ps1 does, and PRISMARINE_ENGINE_REPO from the environment or the private
# config. Run `dart pub get` at the root once before, which puts the pinned
# checkout into $PUB_CACHE\git.
param(
  [string] $Target,
  [string] $Archive
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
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
if (-not $env:MCSM_FLUTTER -and (Test-Path (Join-Path $repo 'data\flutter\bin\flutter.bat'))) {
  $env:MCSM_FLUTTER = Join-Path $repo 'data\flutter'
}
$pubCache = if ($env:PUB_CACHE) { $env:PUB_CACHE } else { Join-Path $data 'pub-cache' }
# Every tracked pubspec that depends on prismarine pins the same commit, as
# tools/toolchain/prismarine.sh sha checks.
$pins = git -C $repo grep -h -A2 'url: https://prismarine.invalid/prismarine.git' -- '*pubspec.yaml' |
  Select-String -Pattern 'ref: ([0-9a-f]{40})' | ForEach-Object { $_.Matches[0].Groups[1].Value } | Sort-Object -Unique
if (@($pins).Count -ne 1) { throw "fetch_engine: the pubspecs pin $(@($pins).Count) prismarine commits. Pin one with tools/toolchain/prismarine.sh pin." }
$checkout = Join-Path $pubCache "git\prismarine-$pins"
$fetch = Join-Path $checkout 'packages\prismarine_cli\bin\prismarine.dart'
if (-not (Test-Path $fetch)) { throw "fetch_engine: no prismarine checkout at ${checkout}. Run dart pub get at the root." }
# The release repository comes from the private config of private_env.sh when
# the environment has none. The command reads it from the environment.
if (-not $env:PRISMARINE_ENGINE_REPO) {
  $priv = if ($env:MCSM_PRIVATE) { $env:MCSM_PRIVATE } else { Join-Path $repo 'private' }
  foreach ($f in Get-ChildItem (Join-Path $priv 'config') -Filter *.env -ErrorAction SilentlyContinue | Sort-Object Name) {
    foreach ($l in Get-Content $f.FullName) {
      if ($l -match '^PRISMARINE_ENGINE_REPO=(.*)$') { $env:PRISMARINE_ENGINE_REPO = $Matches[1].Trim('"', "'") }
    }
  }
}
$env:PRISMARINE_ENGINE_DIR = Join-Path $data 'engine'
$env:PRISMARINE_PUB_CACHE = $pubCache
if ($env:MCSM_FLUTTER) { $env:PRISMARINE_FLUTTER = $env:MCSM_FLUTTER }
if ($Archive) { $env:PRISMARINE_ENGINE_ARCHIVE = $Archive }
$fetchArgs = @('run', 'prismarine_cli:prismarine', 'engine', 'fetch')
if ($Target) { $fetchArgs += "--target=$Target" }
$dart = if ($env:MCSM_FLUTTER) { Join-Path $env:MCSM_FLUTTER 'bin\dart.bat' } else { 'dart' }
Push-Location (Join-Path $repo 'tools\mcsm')
try { & $dart @fetchArgs } finally { Pop-Location }
exit $LASTEXITCODE
