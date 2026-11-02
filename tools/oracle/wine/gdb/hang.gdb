# hang.gdb : where is every thread of the Wine oracle's game? For a hang:
# wine-oracle.sh bt (or recover) runs it through winedbg's gdb proxy, then
# detaches; the game keeps its state (attach + detach don't stop it for good).
# Frames are the exe's raw addresses (no symbols): look them up in
# data/research/2026-10-10/anim-translation/full_text.asm.
set pagination off
set confirm off
set displaced-stepping off
echo FRAME\n
x/1uw {{frame_counter}}
echo THREADS\n
info threads
echo BACKTRACES\n
thread apply all bt 10
echo MAIN_THREAD_REGS\n
thread 1
info registers
detach
quit
