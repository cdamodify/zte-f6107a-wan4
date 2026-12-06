#!/bin/sh
# ZTE CMDPARAMINFO boot hook.
# cspd starts this on the 0x1103 (START) event. The real work runs in a
# detached worker because pc/csp_exec_cmd kills long-running hook processes.
# NOTE: the firmware /bin/sh has math support disabled, so no $(( )).
LOG=/var/tmp/cmdparam_hook

if [ "$1" = "worker" ]; then
  # 1. Wait until wlan_mgr answers CLI commands (max ~120s)
  for n in $(/userconfig/busybox_zte seq 1 24); do
    sendcmd 1 wlan_mgr status >/dev/null 2>&1 && break
    sleep 5
  done
  echo "worker: wlan_mgr tries=$n" >> "$LOG"

  # 2. Enable STAIF and load the 5 GHz STA profile. Do NOT re-issue these
  #    while associating: "apcli 1" reloads the profile and resets the FSM.
  for r in 1 2 3; do
    sendcmd 1 wlan_mgr apcli on >/dev/null 2>&1
    sleep 8
    sendcmd 1 wlan_mgr apcli 1 >/dev/null 2>&1
    for n in $(/userconfig/busybox_zte seq 1 8); do
      /sbin/iwconfig apcli5g0 2>/dev/null | grep -q 'Access Point: [0-9A-Fa-f][0-9A-Fa-f]:' && break
      sleep 5
    done
    /sbin/iwconfig apcli5g0 2>/dev/null | grep -q 'Access Point: [0-9A-Fa-f][0-9A-Fa-f]:' && break
  done
  echo "worker: assoc retry=$r" >> "$LOG"
  /sbin/iwconfig apcli5g0 >> "$LOG" 2>&1

  # 3. Routed WAN (delif apcli5g0, DHCP, NAT, policy rules)
  /userconfig/wan_up.sh >> /var/tmp/wan_up.worker.log 2>&1
  echo "worker: wan_up done $(date)" >> "$LOG"

  # 4. cspd may put apcli5g0 back into br0 on link events
  while true; do
    sleep 30
    brctl show br0 2>/dev/null | grep -qw apcli5g0 && brctl delif br0 apcli5g0 2>/dev/null
  done
fi

echo "CMDPARAM_HOOK $(date)" > "$LOG"
nohup /userconfig/boot_hook.sh worker </dev/null >/var/tmp/boot_worker.log 2>&1 &
exit 0
