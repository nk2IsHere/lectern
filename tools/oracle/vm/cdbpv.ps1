# cdbpv.ps1 <script>: a non-invasive cdb (-pv) on the live game runs <script> (it must end with q); output in C:\mcsm\oracle\cdbpv.out
param([string]$s)
$cdb = "C:\Program Files (x86)\Windows Kits\10\Debuggers\x86\cdb.exe"
$id = (Get-Process GameApp).Id
cmd /c "`"$cdb`" -pv -p $id -cf $s > C:\mcsm\oracle\cdbpv.out 2>&1"
