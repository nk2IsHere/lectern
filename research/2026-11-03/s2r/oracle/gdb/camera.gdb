# BufferCamera's fill 0x14052dfb0 (rcx = the buffer, rdx = the view's parameters), at its call
# sites in the 3D views (not the UI's at 0x14047188a): per call the site, the view struct (0x160
# bytes) and, after the call, the filled buffer (0x2a0 bytes).
break *0x14019b731
break *0x14019bb21
break *0x14019cbb4
break *0x14019d023
break *0x14019d7d1
break *0x14019dbde
break *0x1401a7e08
break *0x14042ad53
break *0x140537301
break *0x1408f5d1d
set $i = 0
set $n = 0
while $i < 6 && $n < 40
  continue
  set $n = $n + 1
  if $pc >= 0x140000000 && $pc < 0x141000000
    printf "CALL at=%lx buf=%lx view=%lx\n", $pc, $rcx, $rdx
    x/88wx $rdx
    set $buf = $rcx
    tbreak *($pc + 5)
    continue
    printf "FILLED buf=%lx at=%lx\n", $buf, $pc
    x/168wx $buf
    set $i = $i + 1
  end
end
delete
detach
quit
