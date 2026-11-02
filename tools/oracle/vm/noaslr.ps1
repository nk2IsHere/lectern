# Clears IMAGE_DLLCHARACTERISTICS_DYNAMIC_BASE (0x40) in the VM's local copy of GameApp.exe so it loads at
# its preferred base 0x400000 and the traced VAs are the run-time addresses. The original is kept as
# C:\mcsm\oracle\GameApp.orig.exe. Never do this to the owner's installs; the VM copy is local only.
$f = "C:\mcsm\oracle\s1\GameApp.exe"
if (-not (Test-Path C:\mcsm\oracle\GameApp.orig.exe)) { Copy-Item $f C:\mcsm\oracle\GameApp.orig.exe }
$b = [IO.File]::ReadAllBytes($f)
$o = [BitConverter]::ToInt32($b, 0x3c) + 24 + 70
$b[$o] = $b[$o] -band 0xBF
[IO.File]::WriteAllBytes($f, $b)
"DllCharacteristics now {0:x}" -f [BitConverter]::ToUInt16($b, $o)
