# Enlighten outputs without worker-thread breakpoints (gdb's step-over through
# winedbg breaks when two job threads hit at once). Both breakpoints are on the
# main thread inside the Enlighten update 0x1401e3280:
#  A 0x1401e47f7: a SolveIrradianceJob was just set up (rbx = job, rsi =
#    RenderEnlightenSystem, r14 = its system data, [r14+0x10] = RadSystemCore);
#    0x14018cf60 has mapped the EnlightenTexture for it: [rbx+0x88] = output,
#    [rbx+0xa8] = row pitch, [rbx+0xac] = slice size (two slices: irradiance,
#    directional). Records them.
#  B 0x1401e3280: the next frame's update starts; the jobs of the frame before
#    have run, so their outputs are dumped, with each system's input lighting
#    buffer (RenderEnlightenSystem+0x20; total size at +0x14).
set $n = 0
set $frame = 0
break *0x1401e47f7
break *0x1401e3280
while $frame < 4
  continue
  if $pc == 0x1401e47f7
    set $core = *(long*)($r14+0x10)
    eval "set $o%d = %lu", $n, *(long*)($rbx+0x88)
    eval "set $s%d = %d", $n, *(int*)($rbx+0xac)
    eval "set $g%d = %lu", $n, *(int*)($core+8)
    eval "set $r%d = %lu", $n, $rsi
    printf "SYS frame=%d n=%d rsys=%lx core=%lx guid=%lx w=%d h=%d pitch=%d slice=%d out=%lx\n", $frame, $n, $rsi, $core, *(int*)($core+8), *(int*)($core+0x10), *(int*)($core+0x14), *(int*)($rbx+0xa8), *(int*)($rbx+0xac), *(long*)($rbx+0x88)
    set $n = $n + 1
  else
    printf "UPDATE frame=%d recorded=%d\n", $frame, $n
    set $k = 0
    while $k < $n
      eval "dump binary memory @OUT@/out_f%d_%d.bin $o%d ($o%d + 2 * $s%d)", $frame, $k, $k, $k, $k
      eval "set $ilb = *(long*)($r%d + 0x20)", $k
      printf "  ILB k=%d at %lx size=%d prec=%d\n", $k, $ilb, *(int*)($ilb+0x14), *(int*)($ilb+0x1c)
      eval "dump binary memory @OUT@/ilb_f%d_%d.bin $ilb ($ilb + *(int*)($ilb+0x14))", $frame, $k
      set $k = $k + 1
    end
    set $n = 0
    set $frame = $frame + 1
  end
end
delete
detach
quit
