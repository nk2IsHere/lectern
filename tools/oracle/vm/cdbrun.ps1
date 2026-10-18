# runs cdb on the live game with the script named in cdbscript.txt; stop by copying ctl_stop.cdb over ctl.cdb (a PeekMessageW breakpoint runs ctl.cdb)
$s = (Get-Content C:\mcsm\oracle\cdbscript.txt).Trim()
Copy-Item C:\mcsm\oracle\ctl_run.cdb C:\mcsm\oracle\ctl.cdb -Force
$cdb = "C:\Program Files (x86)\Windows Kits\10\Debuggers\x86\cdb.exe"
$id = (Get-Process GameApp).Id
cmd /c "`"$cdb`" -pd -p $id -cf $s > C:\mcsm\oracle\cdb.out 2>&1"
