# Registers the oracle's scheduled tasks. GUI ones (/it, no password) run in the logged-in desktop session;
# oracle-cdb runs in the background (password) so it survives the SSH session that starts it.
# setup.sh passes the VM account and its password (MCSM_VM_USER, MCSM_VM_PASS from the private config).
param([Parameter(Mandatory)][string]$User, [Parameter(Mandatory)][string]$Pass)
foreach ($n in "shot","game","redist","input") {
  schtasks /create /tn "oracle-$n" /tr "powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File C:\mcsm\oracle\$n.ps1" /sc once /st 23:59 /ru $User /it /rl HIGHEST /f
}
schtasks /create /tn oracle-cdb /tr "powershell -NoProfile -ExecutionPolicy Bypass -File C:\mcsm\oracle\cdbrun.ps1" /sc once /st 23:59 /ru $User /rp $Pass /rl HIGHEST /f
