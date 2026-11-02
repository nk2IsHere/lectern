# A sequence of Enlighten frames: irr2.gdb's output/input-lighting dumps plus
# the Enlighten light structs handed to each system's input job (lights.gdb).
set $n = 0
set $frame = 0
break *0x1401e47f7
break *0x1401e3280
break *0x1401e3f82
while $frame < 10
  continue
  if $pc == 0x1401e47f7
    set $core = *(long*)($r14+0x10)
    eval "set $o%d = %lu", $n, *(long*)($rbx+0x88)
    eval "set $s%d = %d", $n, *(int*)($rbx+0xac)
    eval "set $r%d = %lu", $n, $rsi
    printf "SYS frame=%d n=%d rsys=%lx core=%lx guid=%lx w=%d h=%d pitch=%d slice=%d out=%lx\n", $frame, $n, $rsi, $core, *(int*)($core+8), *(int*)($core+0x10), *(int*)($core+0x14), *(int*)($rbx+0xa8), *(int*)($rbx+0xac), *(long*)($rbx+0x88)
    set $n = $n + 1
  end
  if $pc == 0x1401e3f82
    printf "LIGHT frame=%d job=%lx scenelight=%lx elight=%lx\n", $frame, $r14, *(long*)($rbx+8), $rax
    x/24wx $rax
  end
  if $pc == 0x1401e3280
    printf "UPDATE frame=%d recorded=%d\n", $frame, $n
    set $k = 0
    while $k < $n
      eval "dump binary memory @OUT@/out_f%d_%d.bin $o%d ($o%d + 2 * $s%d)", $frame, $k, $k, $k, $k
      eval "set $ilb = *(long*)($r%d + 0x20)", $k
      eval "dump binary memory @OUT@/ilb_f%d_%d.bin $ilb ($ilb + *(int*)($ilb+0x14))", $frame, $k
      eval "set $bb = *(long*)($r%d + 0x50)", $k
      eval "dump binary memory @OUT@/bb_f%d_%d.bin $bb ($bb + 0x40)", $frame, $k
      set $k = $k + 1
    end
    set $n = 0
    set $frame = $frame + 1
  end
end
delete
detach
quit
