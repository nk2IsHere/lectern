# Runs C:\mcsm\oracle\input.txt in the desktop session: lines "click x y", "rclick x y", "move x y", "keydown/keyup <vk hex>", "key <vk hex>", "sleep <ms>", "focus"
Add-Type @"
using System; using System.Runtime.InteropServices;
public class In {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, IntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint f, IntPtr e);
  [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint c, uint t);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int cx, int cy, uint f);
}
"@
[In]::SetProcessDPIAware() | Out-Null
foreach ($l in Get-Content C:\mcsm\oracle\input.txt) {
  $a = $l -split ' '
  switch ($a[0]) {
    "focus" { $p = Get-Process GameApp -ErrorAction SilentlyContinue; if ($p) { [In]::SetForegroundWindow($p.MainWindowHandle) | Out-Null } }
    "movewin" { $p = Get-Process GameApp; [In]::SetWindowPos($p.MainWindowHandle,[IntPtr]::Zero,[int]$a[1],[int]$a[2],0,0,0x15) | Out-Null }
    "move"  { [In]::SetCursorPos([int]$a[1], [int]$a[2]) | Out-Null }
    "click" { [In]::SetCursorPos([int]$a[1], [int]$a[2]) | Out-Null; Start-Sleep -m 80; [In]::mouse_event(2,0,0,0,[IntPtr]::Zero); Start-Sleep -m 80; [In]::mouse_event(4,0,0,0,[IntPtr]::Zero) }
    "rclick" { [In]::SetCursorPos([int]$a[1], [int]$a[2]) | Out-Null; Start-Sleep -m 80; [In]::mouse_event(8,0,0,0,[IntPtr]::Zero); Start-Sleep -m 80; [In]::mouse_event(0x10,0,0,0,[IntPtr]::Zero) }
    "lhold" { [In]::mouse_event(2,0,0,0,[IntPtr]::Zero); Start-Sleep -m ([int]$a[1]); [In]::mouse_event(4,0,0,0,[IntPtr]::Zero) }
    "keydown" { $vk=[byte][Convert]::ToInt32($a[1],16); [In]::keybd_event($vk,[byte][In]::MapVirtualKey($vk,0),0,[IntPtr]::Zero) }
    "keyup" { $vk=[byte][Convert]::ToInt32($a[1],16); [In]::keybd_event($vk,[byte][In]::MapVirtualKey($vk,0),2,[IntPtr]::Zero) }
    "key"   { $vk=[byte][Convert]::ToInt32($a[1],16); $sc=[byte][In]::MapVirtualKey($vk,0); [In]::keybd_event($vk,$sc,0,[IntPtr]::Zero); Start-Sleep -m 80; [In]::keybd_event($vk,$sc,2,[IntPtr]::Zero) }
    "sleep" { Start-Sleep -m ([int]$a[1]) }
  }
}
"done" | Out-File C:\mcsm\oracle\input.done
