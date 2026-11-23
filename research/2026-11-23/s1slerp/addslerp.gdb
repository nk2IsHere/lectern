# addslerp.gdb : GameApp.exe's slerp from the identity as it runs. At the
# entry of 0x675830(out, a, b, t) (the additive weight's slerp; its callers
# pass a = the identity 0xd894c4) prints the caller, a, b and t (float bits),
# and before its return (0x67599a, out written) the result. Stops after $max
# calls. Run with the Wine oracle stepping a scene at 1/30 s (run.sh):
#   tools/oracle/wine/gdb.sh research/2026-11-23/s1slerp/addslerp.gdb 540
set pagination off
set confirm off
set displaced-stepping off
handle SIGSEGV nostop noprint pass
handle SIGUSR1 nostop noprint pass
handle SIGUSR2 nostop noprint pass
handle SIGILL nostop noprint pass
handle SIGBUS nostop noprint pass
handle SIGPIPE nostop noprint pass
handle SIGQUIT nostop noprint pass
handle SIGTRAP stop print
set $max = 2000
set $n = 0
set $armed = 0
break *0x675830
commands
  silent
  set $sp = (unsigned int)$esp
  set $a = *(unsigned int *)($sp + 8)
  set $b = *(unsigned int *)($sp + 12)
  printf "IN ret=%08x a=%08x %08x %08x %08x q=%08x %08x %08x %08x w=%08x\n", *(unsigned int *)$sp, *(unsigned int *)$a, *(unsigned int *)($a + 4), *(unsigned int *)($a + 8), *(unsigned int *)($a + 12), *(unsigned int *)$b, *(unsigned int *)($b + 4), *(unsigned int *)($b + 8), *(unsigned int *)($b + 12), *(unsigned int *)($sp + 16)
  set $armed = 1
  continue
end
break *0x67599a
commands
  silent
  if $armed
    printf "OUT %08x %08x %08x %08x\n", *(unsigned int *)$eax, *(unsigned int *)($eax + 4), *(unsigned int *)($eax + 8), *(unsigned int *)($eax + 12)
    set $armed = 0
    set $n = $n + 1
    if $n >= $max
      delete
      detach
      quit
    end
  end
  continue
end
echo ARMED\n
continue
delete
detach
quit
