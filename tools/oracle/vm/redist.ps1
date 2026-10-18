$r = "C:\mcsm\oracle\s1\__redist"
Start-Process -Wait "$r\MSVC2010\vcredist_x86.exe" -ArgumentList "/q /norestart"
Start-Process -Wait "$r\DirectX\DXSETUP.exe" -ArgumentList "/silent"
"vc: $(Test-Path C:\Windows\SysWOW64\msvcr100.dll) dx: $(Test-Path C:\Windows\SysWOW64\d3dx9_43.dll)" | Out-File C:\mcsm\oracle\redist.log
