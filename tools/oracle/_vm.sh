# Sourced by the oracle tools. MCSM_VM picks the VM: 1 = mcsm-win (SSH on the
# workstation's 127.0.0.1:2222), n = mcsm-win<n> (2221 + n). Each VM has its own
# staging dir on the workstation, so two agents' shots and logs don't mix.
vm=${MCSM_VM:-1}
P=$((2221 + vm))
W=/mnt/storagelinux/mcsm/oracle
[[ $vm == 1 ]] || W=$W$vm
