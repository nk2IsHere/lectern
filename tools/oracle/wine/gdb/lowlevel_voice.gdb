# lowlevel_voice.gdb : how a LanguageRes line plays (fix-ep107b, 2026-11-01).
# 0x6278a0: the speaker has a Dialog Event (the SoundEventData path);
# 0x627988: it has none (the fallback: a low-level channel). 0xb4d9e0 is the
# System::playSound thunk, 0xb4d902 System::createSound; 0x9e06de logs the
# group record (Symbol at +0x10) a low-level channel is moved into
# (bus:/Voice = 3f1ba5aa5f3c9eef for voices). Run it with
#   tools/oracle/wine/gdb.sh lowlevel_voice.gdb 300
# while a harness script plays the dialog; stop the game afterwards
# (tools/oracle/wine/stop.sh): under Wine 11 this gdb did not detach on the
# timeout's SIGINT once the breakpoints had fired.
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
define chain
  set $t1 = (unsigned int)$ebp
  set $t2 = 0
  while $t2 < 6 && $t1 > 0x10000
    printf " %08x", *(unsigned int *)($t1 + 4)
    set $t1 = *(unsigned int *)$t1
    set $t2 = $t2 + 1
  end
  printf "\n"
end
break *{{voice_dialog_event}}
commands
  silent
  printf "EVENTBRANCH frame=%u", *(unsigned int *){{frame_counter}}
  chain
  set $n = $n + 1
  if $n > 400
    delete
    detach
    quit
  end
  continue
end
break *{{voice_low_level}}
commands
  silent
  printf "FALLBACK frame=%u", *(unsigned int *){{frame_counter}}
  chain
  set $n = $n + 1
  continue
end
break *{{fmod_system_play_sound}}
commands
  silent
  printf "PLAYSOUND frame=%u ret=%08x sys=%08x sound=%08x group=%08x paused=%u", *(unsigned int *){{frame_counter}}, *(unsigned int *)(unsigned int)$esp, *(unsigned int *)((unsigned int)$esp+4), *(unsigned int *)((unsigned int)$esp+8), *(unsigned int *)((unsigned int)$esp+12), *(unsigned char *)((unsigned int)$esp+16)
  chain
  set $n = $n + 1
  continue
end
break *{{fmod_system_create_sound}}
commands
  silent
  printf "CREATESOUND frame=%u ret=%08x mode=%08x", *(unsigned int *){{frame_counter}}, *(unsigned int *)(unsigned int)$esp, *(unsigned int *)((unsigned int)$esp+12)
  chain
  set $n = $n + 1
  continue
end
break *{{voice_group_record}}
commands
  silent
  printf "GROUPREC frame=%u chan=%08x sym=%08x%08x chansym=%08x%08x\n", *(unsigned int *){{frame_counter}}, *(unsigned int *)($esi+0xd4), *(unsigned int *)($edi+0x14), *(unsigned int *)($edi+0x10), *(unsigned int *)($esi+0x5c), *(unsigned int *)($esi+0x58)
  continue
end
echo ARMED\n
continue
delete
detach
quit
