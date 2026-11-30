#!/bin/sh
# Bring up eth3 as DHCP WAN while keeping LAN3 (eth2) management access.
# Tested on ZTE F6107A (AIS), firmware V9.0.10P2N14D.
BB=/userconfig/busybox_zte
SCRIPT=/userconfig/udhcpc.script

[ -x "$BB" ] || exit 1
cp "$SCRIPT" /var/tmp/udhcpc.script
chmod +x /var/tmp/udhcpc.script
cp "$BB" /var/tmp/busybox
chmod +x /var/tmp/busybox

# Firmware policy routing marks LAN frames; make those marks use the main table
# so LAN clients can reach the default route via eth3.
ip rule del pref 90 2>/dev/null
ip rule del pref 91 2>/dev/null
ip rule del pref 92 2>/dev/null
ip rule del pref 93 2>/dev/null
ip rule del pref 94 2>/dev/null
ip rule add pref 90 fwmark 0x1/0xff lookup main 2>/dev/null
ip rule add pref 91 fwmark 0x2/0xff lookup main 2>/dev/null
ip rule add pref 92 fwmark 0x3/0xff lookup main 2>/dev/null
ip rule add pref 93 fwmark 0x4/0xff lookup main 2>/dev/null
ip rule add pref 94 fwmark 0x5/0xff lookup main 2>/dev/null

echo 0 > /proc/sys/net/ipv4/conf/br0/rp_filter 2>/dev/null
echo 1 > /proc/sys/net/ipv4/ip_forward

killall udhcpc 2>/dev/null
ifconfig eth3 up
sleep 1
/var/tmp/busybox udhcpc -i eth3 -s /var/tmp/udhcpc.script -b -t 3 -T 2

iptables -t nat -C POSTROUTING -o eth3 -j MASQUERADE 2>/dev/null || \
  iptables -t nat -A POSTROUTING -o eth3 -j MASQUERADE
iptables -C FORWARD -i br0 -o eth3 -j ACCEPT 2>/dev/null || \
  iptables -A FORWARD -i br0 -o eth3 -j ACCEPT
iptables -C FORWARD -i eth3 -o br0 -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || \
  iptables -A FORWARD -i eth3 -o br0 -m state --state RELATED,ESTABLISHED -j ACCEPT

echo "wan_up done $(date)" > /var/tmp/wan_up.log
