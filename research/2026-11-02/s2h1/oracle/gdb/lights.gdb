# Which lights reach Enlighten's input lighting: main-thread breakpoints in
# the Enlighten update 0x1401e3280.
#  0x1401e3f14: per system (r14 = its EnlightenInputLightingJob), [rsp+0x70] =
#    lights gathered this frame (0x150-byte records at [rbp+0x98]).
#  0x1401e3f82: a light was added to the job (rbx = gathered record, [rbx+8] =
#    the scene light, r12 = scene light + 0x50, rax = the Enlighten light
#    struct from 0x1401eeff0).
break *0x1401e3f14
break *0x1401e3f82
set $i = 0
while $i < 24
  continue
  if $pc == 0x1401e3f14
    printf "SYSJOB job=%lx gathered=%d\n", $r14, *(int*)($rsp+0x70)
  else
    printf "  LIGHT rec=%lx scenelight=%lx type=%d elight=%lx etype=%d  rec: %08x %08x %08x %08x | %f %f %f %f %f %f\n", $rbx, *(long*)($rbx+8), *(int*)$r12, $rax, *(int*)$rax, *(int*)($rbx+0x20), *(int*)($rbx+0x24), *(int*)($rbx+0x28), *(int*)($rbx+0x2c), *(float*)($rbx+0x20), *(float*)($rbx+0x24), *(float*)($rbx+0x28), *(float*)($rbx+0x30), *(float*)($rbx+0x34), *(float*)($rbx+0x38)
    x/32wx $rax
  end
  set $i = $i + 1
end
delete
detach
quit
