# Builds the Windows release of the player for the CPU of this computer, x64 or
# arm64: the release folder with the mcsm tool, impellerc, the mods, the shader
# sources and the C++ runtime inside, packed as a zip with its SHA-256.
#
#   powershell -File tools\release\windows.ps1 [-Out <folder>] [-NoBuild]
#
# -Out is the folder of the zip, build\release of the repository by default.
# -NoBuild packs the folder of the last `prismarine build windows`. The app's
# name is PRODUCT_NAME of the macOS runner's AppInfo.xcconfig, the one place
# that sets it. The executable comes from the Windows runner's CMakeLists.txt.
param([string]$Out = '', [switch]$NoBuild)
$ErrorActionPreference = 'Stop'

function Must([string]$what) {
  if ($LASTEXITCODE -ne 0) { throw "windows.ps1: $what failed with exit code $LASTEXITCODE" }
}

$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$appSrc = Join-Path $repo 'apps\mcsm_player'
if ($Out -eq '') { $Out = Join-Path $repo 'build\release' }
$name = (Select-String -Path "$appSrc\macos\Runner\Configs\AppInfo.xcconfig" -Pattern '^PRODUCT_NAME *= *(.+)$').Matches[0].Groups[1].Value.Trim()
$binary = (Select-String -Path "$appSrc\windows\CMakeLists.txt" -Pattern '^set\(BINARY_NAME "(.+)"\)').Matches[0].Groups[1].Value
$version = (Select-String -Path "$appSrc\pubspec.yaml" -Pattern '^version: *([0-9.]+)').Matches[0].Groups[1].Value
$engine = (Select-String -Path "$appSrc\prismarine.yaml" -Pattern '^engine: *(.+)$').Matches[0].Groups[1].Value.Trim()
$commit = (git -C $repo rev-parse --short=8 HEAD)
$cpu = switch ([Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()) {
  'X64' { 'x64' }
  'Arm64' { 'arm64' }
  default { throw "windows.ps1: no release for the CPU $_" }
}
$work = Join-Path $repo 'build\release-work\windows'
if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory -Force $work, $Out | Out-Null
"release: $name $version for $cpu at $commit on $engine"

# The player.
Set-Location $appSrc
if (-not $NoBuild) { prismarine build windows; Must 'prismarine build windows' }
# The engine's paths, which exist once the build has fetched the engine.
prismarine env --shell=powershell | Out-String | Invoke-Expression
$built = Join-Path $appSrc "build\windows\$cpu\runner\Release"
if (-not (Test-Path "$built\$binary.exe")) { throw "windows.ps1: no $built\$binary.exe; build it with prismarine build windows" }
$folder = Join-Path $work $name
Copy-Item -Recurse $built $folder

# The C++ runtime that the player and the native libraries link, from the
# newest Visual Studio, for a computer without the redistributable.
$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath
$crt = Get-ChildItem "$vs\VC\Redist\MSVC\*\$cpu\Microsoft.VC*.CRT" -Directory | Sort-Object FullName | Select-Object -Last 1
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  Copy-Item (Join-Path $crt.FullName $dll) $folder
}

# The mcsm tool with its libraries, impellerc and the includes of its shader
# library, in tools\.
Set-Location $repo
prismarine dart pub get | Out-Null; Must 'dart pub get'
Set-Location (Join-Path $repo 'tools\mcsm')
prismarine dart build cli -t bin/mcsm.dart -o (Join-Path $work 'mcsm'); Must 'dart build cli'
$tools = Join-Path $folder 'tools'
Copy-Item -Recurse (Join-Path $work 'mcsm\bundle') $tools
Copy-Item $env:PRISMARINE_IMPELLERC (Join-Path $tools 'bin\impellerc.exe')
Copy-Item -Recurse (Join-Path (Split-Path $env:PRISMARINE_IMPELLERC) 'shader_lib') (Join-Path $tools 'bin\shader_lib')
# The compiler for the mods that are programs of their own and the kernel file
# of the libraries of Dart and Flutter, which `mcsm mods build` reads.
$engineOut = Split-Path $env:PRISMARINE_IMPELLERC
Copy-Item (Join-Path $engineOut 'gen_snapshot.exe') (Join-Path $tools 'bin\gen_snapshot.exe')
Copy-Item (Join-Path $engineOut 'flutter_patched_sdk\platform_strong.dill') (Join-Path $tools 'bin')

# The files that the tools and the player read at run time, at their paths in
# the repository, and bundle.json, which marks the release, in data\.
$res = Join-Path $folder 'data'
Set-Location $repo
foreach ($m in Get-ChildItem 'mods\*\metadata.yml') {
  $rel = 'mods\' + $m.Directory.Name
  robocopy $rel (Join-Path $res $rel) /E /XD packages program /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "windows.ps1: copying $rel failed" }
}
$sources = @('packages\mcsm_convert\lib\effects', 'packages\mcsm_look_scene\shaders')
foreach ($d in $sources) {
  robocopy $d (Join-Path $res $d) /E /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "windows.ps1: copying $d failed" }
}
$files = @(Get-ChildItem 'packages\*\THIRD_PARTY_NOTICES.md') + @(Get-Item 'packages\mcsm_lua\LICENSE-lua')
foreach ($f in $files) {
  $rel = $f.FullName.Substring($repo.Length + 1)
  New-Item -ItemType Directory -Force (Split-Path (Join-Path $res $rel)) | Out-Null
  Copy-Item $f.FullName (Join-Path $res $rel)
}
$info = '{"version": "' + $version + '", "commit": "' + $commit + '", "engine": "' + $engine + '", "target": "windows-' + $cpu + '"}'
[IO.File]::WriteAllText((Join-Path $res 'bundle.json'), "$info`n")
# The mods of Lectern that are programs of their own, with their libraries for
# this CPU.
foreach ($m in Get-ChildItem 'mods\*\program\lib\main.dart') {
  $rel = 'mods\' + $m.Directory.Parent.Parent.Name
  $to = Join-Path $res $rel
  prismarine dart run tools/mcsm/bin/mcsm.dart mods build $rel "--to=$to" "--library=$res"; Must "mods build $rel"
}
& (Join-Path $tools 'bin\mcsm.exe') mods shipped; Must 'mods shipped'
$global:LASTEXITCODE = 0

# The zip holds the folder itself, so that it unpacks into one folder. The tar
# of Windows writes the zip with forward slashes, which every unzip reads.
$zip = Join-Path $Out "$name-$version-windows-$cpu.zip"
if (Test-Path $zip) { Remove-Item -Force $zip }
tar.exe -a -c -f $zip -C $work $name; Must 'tar'
$sum = (Get-FileHash -Algorithm SHA256 $zip).Hash.ToLower()
[IO.File]::WriteAllText("$zip.sha256", "$sum  $(Split-Path -Leaf $zip)`n")
$unpacked = (Get-ChildItem -Recurse -File $folder | Measure-Object -Sum Length).Sum
"release: $zip, $([int]($unpacked / 1MB)) MB unpacked, $([int]((Get-Item $zip).Length / 1MB)) MB packed"
