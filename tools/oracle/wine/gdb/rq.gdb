# rq.gdb : gdb version of vm/rq.cdb, for the Wine oracle. Dumps the render
# quality state with no breakpoints, then detaches (the game runs on).
#   tools/oracle/wine/gdb.sh rq.gdb      (log: logs/gdb-rq.log on the workstation)
# The game is 32-bit code in a 64-bit (WoW64) Linux process: addresses are the
# exe's own (no ASLR), memory reads work as in cdb.
set pagination off
set confirm off
echo LEVEL\n
x/2xw *(unsigned int *)0xdec370 + 0x68
echo MASKS\n
x/3xw *(unsigned int *)0xdec370
echo PLATMASKS\n
x/14xw *(unsigned int *)0xdec370 + 0x70
echo CAPS\n
x/1xw 0xdd9060
echo AA\n
x/4xb 0xdd3d74
x/2xw 0xdd3d78
echo RT\n
x/160xw 0xe1fbe0
echo POSTSRC\n
x/4xw 0xe04bd4
echo DETACH\n
detach
quit
