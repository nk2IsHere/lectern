# The box the camera's view test reads (render object +0x22c, at the call
# of the box-in-planes test in the view loop) for every render object over
# two frames: whether a skinned mesh's box is its stored mBoundingBox or
# changes with the pose. Prints the object and its six floats per hit, then
# the sphere the test before it reads (+0x21c, radius +0x228) and the
# scale at +0x298.
set $n = 0
break *0x14035e829
while $n < 162
  continue
  printf "BOX obj=%lx tid=%d %f %f %f %f %f %f\n", $r15, $_thread, *(float*)($r15+0x22c), *(float*)($r15+0x230), *(float*)($r15+0x234), *(float*)($r15+0x238), *(float*)($r15+0x23c), *(float*)($r15+0x240)
  printf "SPH obj=%lx %f %f %f %f scale %f\n", $r15, *(float*)($r15+0x21c), *(float*)($r15+0x220), *(float*)($r15+0x224), *(float*)($r15+0x228), *(float*)($r15+0x298)
  set $n = $n + 1
end
delete
detach
quit
