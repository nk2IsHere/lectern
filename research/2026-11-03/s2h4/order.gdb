# Where a frame queues Enlighten's material changes relative to its
# Enlighten update: per main-loop frame (0x1401271f0), the meshes drawn
# (RenderObject_Mesh's draw, 0x14035ea10) and albedo changes queued
# (0x1401e30c0) before and after the update (0x1401e3280); the first
# change's stack, deep enough for the draw's callers.
set $f = 0
set $u = 0
set $db = 0
set $da = 0
set $qb = 0
set $qa = 0
set $after = 0
set $first = -1
break *0x1401271f0
break *0x1401e3280
break *0x14035ea10
break *0x1401e30c0
while $first < 0 || $f < $first + @FRAMES@
  continue
  if $pc == 0x1401271f0
    if $f > 0
      printf "F %d updates %d draws before %d after %d changes before %d after %d\n", $f, $u, $db, $da, $qb, $qa
    end
    set $f = $f + 1
    set $u = 0
    set $db = 0
    set $da = 0
    set $qb = 0
    set $qa = 0
    set $after = 0
  end
  if $pc == 0x1401e3280
    set $u = $u + 1
    set $after = 1
  end
  if $pc == 0x14035ea10
    if $after
      set $da = $da + 1
    else
      set $db = $db + 1
    end
  end
  if $pc == 0x1401e30c0
    if $first < 0
      set $first = $f
      printf "STACK\n"
      x/1600gx $rsp
    end
    if $after
      set $qa = $qa + 1
    else
      set $qb = $qb + 1
    end
  end
end
delete
detach
quit
