# rq.gdb : gdb version of vm/rq.cdb, for the Wine oracle. Dumps the render
# quality state with no breakpoints, then detaches (the game runs on).
#   tools/oracle/wine/gdb.sh rq.gdb      (log: logs/gdb-rq.log on the workstation)
# The game is 32-bit code in a 64-bit (WoW64) Linux process: addresses are the
# exe's own (no ASLR), memory reads work as in cdb.
set pagination off
set confirm off
echo LEVEL\n
x/2xw *(unsigned int *){{render_settings}} + 0x68
echo MASKS\n
x/3xw *(unsigned int *){{render_settings}}
echo PLATMASKS\n
x/14xw *(unsigned int *){{render_settings}} + 0x70
echo CAPS\n
x/1xw {{render_caps}}
echo AA\n
x/4xb {{render_aa}}
x/2xw {{render_aa_size}}
echo RT\n
x/160xw {{render_targets}}
echo POSTSRC\n
x/4xw {{render_post_source}}
echo DETACH\n
detach
quit
