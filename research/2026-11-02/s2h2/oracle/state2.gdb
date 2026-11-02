# Whole Enlighten state per frame plus probe set outputs (agent s2h2), main-thread breakpoints only
# (worker-thread ones break gdb's step-over through winedbg). @FRAMES@ frames.
#  A 0x1401e47f7  a system's solve job was set up (rbx = job, rsi =
#                 RenderEnlightenSystem): records it and its output mapping.
#  J 0x1401e3f14  a system's input job before its lights (r14 = job): dumps
#                 the queued material changes (job+0x80, 0x30 bytes each,
#                 count job+0x98).
#  L 0x1401e3f82  a light was added to the input job (rax = SDK light
#                 struct from 0x1401eeff0, rbx = gathered record): dumps it.
#  V 0x1401e4185  the light's visibility bits were copied (rbx = copy, esi =
#                 size; job+0x90[light] = rbx): dumps them.
# Convenience variables must not be register names ($cl is CL, $ps is EFLAGS).
#  P 0x1401e4509  a probe set's job was set up (rsi = RenderEnlightenProbeSet:
#                 output +0x28, its size in bytes +0x30): records it.
#  B 0x1401e3280  the next frame's update: the previous frame's jobs are done;
#                 dumps every recorded system's output texture (2 slices), and
#                 its input lighting, incident lighting, bounce, albedo,
#                 emissive, transparency and persistent buffers.
set $n = 0
set $frame = 0
set $nl = 0
set $nj = 0
break *0x1401e47f7
break *0x1401e3280
break *0x1401e3f14
break *0x1401e3f82
break *0x1401e4185
break *0x1401e4509
set $np = 0
while $frame < @FRAMES@
  continue
  if $pc == 0x1401e47f7
    eval "set $o%d = %lu", $n, *(long*)($rbx+0x88)
    eval "set $s%d = %d", $n, *(int*)($rbx+0xac)
    eval "set $r%d = %lu", $n, $rsi
    set $core = *(long*)($r14+0x10)
    printf "SYS frame=%d n=%d rsys=%lx guid=%x w=%d h=%d pitch=%d slice=%d out=%lx\n", $frame, $n, $rsi, *(int*)($core+8), *(int*)($core+0x10), *(int*)($core+0x14), *(int*)($rbx+0xa8), *(int*)($rbx+0xac), *(long*)($rbx+0x88)
    set $n = $n + 1
  end
  if $pc == 0x1401e3f14
    printf "JOB frame=%d j=%d job=%lx gathered=%d matq=%d\n", $frame, $nj, $r14, *(int*)($rsp+0x70), *(int*)($r14+0x98)
    if *(int*)($r14+0x98) > 0
      eval "dump binary memory @OUT@/matq_f%d_%d.bin *(long*)($r14+0x80) (*(long*)($r14+0x80) + 0x30 * *(int*)($r14+0x98))", $frame, $nj
    end
    set $nj = $nj + 1
    set $nl = 0
  end
  if $pc == 0x1401e4509
    eval "set $pp%d = %lu", $np, $rsi
    printf "PROBE frame=%d p=%d probeset=%lx out=%lx size=%d\n", $frame, $np, $rsi, *(long*)($rsi+0x28), *(int*)($rsi+0x30)
    set $np = $np + 1
  end
  if $pc == 0x1401e3f82
    printf "LIGHT frame=%d j=%d l=%d elight=%lx type=%d rec=%lx scenelight=%lx shadow=%lx/%lx\n", $frame, $nj - 1, $nl, $rax, *(int*)$rax, $rbx, *(long*)($rbx+8), *(long*)($rbx+0x10), *(long*)($rbx+0x18)
    eval "dump binary memory @OUT@/light_f%d_%d_%d.bin $rax ($rax + 0x60)", $frame, $nj - 1, $nl
    if *(int*)$rax == 1
      eval "dump binary memory @OUT@/fall_f%d_%d_%d.bin *(long*)($rax+0x38) (*(long*)($rax+0x38) + 0x40)", $frame, $nj - 1, $nl
    end
    if *(int*)$rax == 0
      eval "dump binary memory @OUT@/fall_f%d_%d_%d.bin *(long*)($rax+0x50) (*(long*)($rax+0x50) + 0x40)", $frame, $nj - 1, $nl
    end
    eval "dump binary memory @OUT@/lrec_f%d_%d_%d.bin $rbx ($rbx + 0x150)", $frame, $nj - 1, $nl
    set $nl = $nl + 1
  end
  if $pc == 0x1401e4185
    printf "VIS frame=%d j=%d l=%d at=%lx size=%d\n", $frame, $nj - 1, $nl - 1, $rbx, $rsi
    eval "dump binary memory @OUT@/vis_f%d_%d_%d.bin $rbx ($rbx + $rsi)", $frame, $nj - 1, $nl - 1
  end
  if $pc == 0x1401e3280
    printf "UPDATE frame=%d recorded=%d\n", $frame, $n
    set $k = 0
    while $k < $n
      eval "set $rs = $r%d", $k
      eval "dump binary memory @OUT@/out_f%d_%d.bin $o%d ($o%d + 2 * $s%d)", $frame, $k, $k, $k, $k
      set $ilb = *(long*)($rs + 0x20)
      set $ncl = *(int*)($ilb + 0x10)
      eval "dump binary memory @OUT@/ilb_f%d_%d.bin $ilb ($ilb + *(int*)($ilb+0x14))", $frame, $k
      set $b = *(long*)($rs + 0x18)
      eval "dump binary memory @OUT@/inc_f%d_%d.bin $b ($b + 0x20 + 16 * $ncl)", $frame, $k
      set $b = *(long*)($rs + 0x50)
      eval "dump binary memory @OUT@/bb_f%d_%d.bin $b ($b + 0x20 + 16 * $ncl)", $frame, $k
      set $b = *(long*)($rs + 0x38)
      eval "dump binary memory @OUT@/alb_f%d_%d.bin $b ($b + 0x20 + 4 * $ncl)", $frame, $k
      set $b = *(long*)($rs + 0x40)
      eval "dump binary memory @OUT@/emi_f%d_%d.bin $b ($b + 0x20 + 8 * $ncl)", $frame, $k
      set $b = *(long*)($rs + 0x48)
      eval "dump binary memory @OUT@/tra_f%d_%d.bin $b ($b + 0x20 + $ncl)", $frame, $k
      set $core = *(long*)(*(long*)($rs + 0x10) + 0x10)
      set $b = *(long*)($rs + 0x68)
      eval "dump binary memory @OUT@/per_f%d_%d.bin $b ($b + 8 + 4 * *(int*)(*(long*)($core+0x30) + 8))", $frame, $k
      set $k = $k + 1
    end
    set $k = 0
    while $k < $np
      eval "set $pset = $pp%d", $k
      eval "dump binary memory @OUT@/prb_f%d_%d.bin *(long*)($pset+0x28) (*(long*)($pset+0x28) + *(int*)($pset+0x30))", $frame, $k
      set $k = $k + 1
    end
    set $np = 0
    set $n = 0
    set $nj = 0
    set $frame = $frame + 1
  end
end
delete
detach
quit
