# lochook.gdb : the first 8 "Scene: Location Info" key callbacks on Jesse
# (this = ecx agent, name at +0x28): the frame, the code addresses on the
# stack (no frame pointers) and the LocationInfo (+0x18 attach node, +0x20
# quaternion, +0x30 translation), then detach and quit; it shows which
# capture sets a Location Info (formats/telltale/engine-api/properties.md "A
# transient Location Info value first captures the agent's placement into R"). Bound the
# whole run from outside too (`timeout -s KILL`): gdb -batch keeps waiting
# when SIGINT only stops the inferior.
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
set $hits = 0
break *{{location_info_callback}}
commands
  silent
  set $nm = (char *)($ecx + 0x28)
  if *(unsigned int *)($ecx + 0x28 + 0x14) >= 0x10
    set $nm = *(char **)($ecx + 0x28)
  end
  if $_streq($nm, "Jesse")
    set $hits = $hits + 1
    set $li = *(unsigned int *)($esp + 4)
    printf "LI frame=%u ret=%08x li=%08x", *(unsigned int *){{frame_counter}}, *(unsigned int *)$esp, $li
    set $i = 0
    while $i < 160
      set $w = *(unsigned int *)($esp + $i * 4)
      if $w > {{text_start}} && $w < {{text_end}}
        printf " +%x:%08x", $i * 4, $w
      end
      set $i = $i + 1
    end
    printf "\n  li:"
    set $i = 0
    while $i < 18
      printf " %08x", *(unsigned int *)($li + $i * 4)
      set $i = $i + 1
    end
    printf "\n  f:"
    set $i = 6
    while $i < 18
      printf " %.3f", *(float *)($li + $i * 4)
      set $i = $i + 1
    end
    printf "\n"
    if $hits > 7
      delete
      detach
      quit
    end
  end
  continue
end
continue
