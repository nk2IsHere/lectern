# The material changes Minecraft2.exe queues on a scene's Enlighten object,
# from main-thread breakpoints at the three queue functions, and the frame
# count from the Enlighten update. Ends @FRAMES@ updates after the first change.
#  Q0 0x1401e30c0 albedo (rdx -> instance Symbol, r8 -> material Symbol,
#     r9 -> colour r, g, b, intensity)
#  Q1 0x1401e3160 emissive (same arguments)
#  Q2 0x1401e3200 transparency (xmm3 = value)
#  U  0x1401e3280 the Enlighten update (one per frame and scene)
set $u = 0
set $first = -1
set $n = 0
break *0x1401e30c0
break *0x1401e3160
break *0x1401e3200
break *0x1401e3280
while $first < 0 || $u < $first + @FRAMES@
  continue
  if $pc == 0x1401e3280
    set $u = $u + 1
  else
    if $first < 0
      set $first = $u
    end
    if $pc == 0x1401e3200
      printf "Q2 u=%d inst=%016lx mat=%016lx t=%08x\n", $u, *(long*)$rdx, *(long*)$r8, $xmm3.v4_int32[0]
    else
      printf "Q%d u=%d inst=%016lx mat=%016lx c=%08x %08x %08x %08x obj=%lx\n", ($pc == 0x1401e3160), $u, *(long*)$rdx, *(long*)$r8, *(int*)$r9, *(int*)($r9+4), *(int*)($r9+8), *(int*)($r9+12), $r9-0xb0
    end
    set $n = $n + 1
  end
end
printf "END updates=%d changes=%d\n", $u, $n
delete
detach
quit
