#!/bin/sh
# Bring up a DHCP WAN while keeping LAN3 (eth2) management access.
# Default WAN is the 5 GHz WiFi client apcli5g0; override with WANIF=eth3.
# Tested on ZTE F6107A (AIS), firmware V9.0.10P2N14D.
WANIF=${WANIF:-apcli5g0}
BB=/userconfig/busybox_zte
SCRIPT=/userconfig/udhcpc.script

[ -x "$BB" ] || exit 1

# cspd adds apcli interfaces to br0 when STA is enabled. Remove it so the
# interface can be routed/NATed instead of being part of the LAN bridge.
if brctl show br0 2>/dev/null | grep -qw "$WANIF"; then
  brctl delif br0 "$WANIF"
fi

case "$WANIF" in
  apcli*) sendcmd 1 wlan_mgr apcli on 2>/dev/null ;;
esac

cp "$SCRIPT" /var/tmp/udhcpc.script
chmod +x /var/tmp/udhcpc.script
cp "$BB" /var/tmp/busybox
chmod +x /var/tmp/busybox

# Firmware policy routing marks LAN frames; make those marks use the main table
# so LAN clients can reach the default route via the WAN interface.
for p in 90 91 92 93 94; do
  ip rule del pref "$p" 2>/dev/null
done
ip rule add pref 90 fwmark 0x1/0xff lookup main 2>/dev/null
ip rule add pref 91 fwmark 0x2/0xff lookup main 2>/dev/null
ip rule add pref 92 fwmark 0x3/0xff lookup main 2>/dev/null
ip rule add pref 93 fwmark 0x4/0xff lookup main 2>/dev/null
ip rule add pref 94 fwmark 0x5/0xff lookup main 2>/dev/null
ip route flush cache

echo 0 > /proc/sys/net/ipv4/conf/br0/rp_filter 2>/dev/null
echo 0 > "/proc/sys/net/ipv4/conf/$WANIF/rp_filter" 2>/dev/null
echo 1 > /proc/sys/net/ipv4/ip_forward

killall udhcpc 2>/dev/null
ifconfig "$WANIF" up
sleep 1
/var/tmp/busybox udhcpc -i "$WANIF" -s /var/tmp/udhcpc.script -b -t 3 -T 2

iptables -t nat -C POSTROUTING -o "$WANIF" -j MASQUERADE 2>/dev/null || \
  iptables -t nat -A POSTROUTING -o "$WANIF" -j MASQUERADE
iptables -C FORWARD -i br0 -o "$WANIF" -j ACCEPT 2>/dev/null || \
  iptables -A FORWARD -i br0 -o "$WANIF" -j ACCEPT
iptables -C FORWARD -i "$WANIF" -o br0 -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || \
  iptables -A FORWARD -i "$WANIF" -o br0 -m state --state RELATED,ESTABLISHED -j ACCEPT

echo "wan_up done ($WANIF) $(date)" > /var/tmp/wan_up.log
