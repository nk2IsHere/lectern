# Sourced by the oracle tools. MCSM_VM picks the VM: 1 = mcsm-win (SSH on the
# workstation's 127.0.0.1:2222), n = mcsm-win<n> (2221 + n). Each VM has its own
# staging dir on the workstation, so two agents' shots and logs don't mix.
# Machine settings (MCSM_WS_HOST, MCSM_WS_ROOT, MCSM_VM_USER) come from the
# environment or the private config (tools/toolchain/private_env.sh).
. "$(dirname "${BASH_SOURCE[0]}")/../toolchain/private_env.sh"
mcsm_need MCSM_WS_HOST MCSM_WS_ROOT MCSM_VM_USER
H=$MCSM_WS_HOST
U=$MCSM_VM_USER
vm=${MCSM_VM:-1}
P=$((2221 + vm))
W=$MCSM_WS_ROOT/oracle
[[ $vm == 1 ]] || W=$W$vm
