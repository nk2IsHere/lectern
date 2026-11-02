# startvol.gdb (ep108b): the volume an EventInstance gets before start().
# 0xb4dab8 EventInstance::setVolume thunk (inst, float), 0xb4db36 ::start (inst),
# both on the game's audio thread. Logs every call with the frame (0xdd3ce8).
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
set $n = 0
break *{{fmod_event_set_volume}}
commands
  silent
  printf "VOL frame=%u inst=%08x v=%f ret=%08x\n", *(unsigned int *){{frame_counter}}, *(unsigned int *)((unsigned int)$esp+4), *(float *)((unsigned int)$esp+8), *(unsigned int *)(unsigned int)$esp
  set $n = $n + 1
  if $n > 6000
    delete
    detach
    quit
  end
  continue
end
break *{{fmod_event_start}}
commands
  silent
  printf "START frame=%u inst=%08x ret=%08x\n", *(unsigned int *){{frame_counter}}, *(unsigned int *)((unsigned int)$esp+4), *(unsigned int *)(unsigned int)$esp
  set $n = $n + 1
  continue
end
echo ARMED\n
continue
delete
detach
quit
