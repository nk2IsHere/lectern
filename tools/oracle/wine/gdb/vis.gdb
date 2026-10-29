# vis.gdb : gdb version of vm/vis.cdb (+ visah.cdb, vissv.cdb), for the Wine
# oracle. Logs every Agent::SetVisible (0x4edb90: agent name, the value, a
# short ebp return-address chain) and AgentHide's hidden test (0x7838e9:
# agent name, bl, the agent's +0xb0) for $vis_frames game frames, then
# removes the breakpoints and detaches. Run it with
#   tools/oracle/wine/gdb.sh vis.gdb      (log: logs/gdb-vis.log)
# Notes for gdb on a WoW64 game: the inferior is a 64-bit Linux process
# running the exe's 32-bit code, so $ecx/$esp/$ebp are the low halves of the
# 64-bit registers, `x/i` needs `set architecture i386` to decode, and
# displaced stepping must be off (it would re-decode the stepped-over
# instruction as 64-bit code). Wine's own signals pass through silently.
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

# An MSVC 2010 std::string at $arg0 (+0x10 size, +0x14 capacity): inline
# below 16. gdb splits user-command arguments at spaces: pass a variable.
define msvc_str
  set $ms = $arg0
  if *(unsigned int *)($ms + 0x14) >= 0x10
    printf "\"%s\"", *(char **)$ms
  else
    printf "\"%s\"", (char *)$ms
  end
end

set $vis_frames = 600
set $f0 = *(unsigned int *)0xdd3ce8

# AgentHide's hidden test [vm/visah.cdb]
break *0x7838e9
commands
  silent
  printf "AH frame=%u hide=%u hidden=%u ", *(unsigned int *)0xdd3ce8, $ebx & 0xff, *(unsigned char *)($ecx + 0xb0)
  set $agent = $ecx + 0x28
  msvc_str $agent
  printf "\n"
  if *(unsigned int *)0xdd3ce8 - $f0 > $vis_frames
    delete
    detach
    quit
  end
  continue
end

# Agent::SetVisible [vm/vissv.cdb]: this = ecx, the bool at [esp+4]
break *0x4edb90
commands
  silent
  printf "SV frame=%u vis=%u ", *(unsigned int *)0xdd3ce8, *(unsigned char *)($esp + 4)
  set $agent = $ecx + 0x28
  msvc_str $agent
  printf " STK %08x", *(unsigned int *)(unsigned int)$esp
  set $t1 = (unsigned int)$ebp
  set $t2 = 0
  while $t2 < 6 && $t1 > 0x10000
    printf " %08x", *(unsigned int *)($t1 + 4)
    set $t1 = *(unsigned int *)$t1
    set $t2 = $t2 + 1
  end
  printf "\n"
  if *(unsigned int *)0xdd3ce8 - $f0 > $vis_frames
    delete
    detach
    quit
  end
  continue
end
echo ARMED\n
continue
# Reached when gdb.sh's timeout interrupts (SIGINT) before $vis_frames: lift
# the breakpoints and detach so no int3 stays in the game.
delete
detach
quit
