# บันทึกการสืบค้นเชิงลึก

เอกสารนี้เก็บรายละเอียด/หลักฐานที่ใช้สรุปใน [README.md](../README.md) ข้อมูลละเอียดอ่อนถูก redact

---

## 1. สภาพแวดล้อมและข้อจำกัดพื้นฐาน

### 1.1 rootfs

```text
cat /proc/cmdline
console=ttyAMA0,115200n8 root=/dev/mtdblock9 ro rootfstype=jffs2 mem=256M
```

```text
cat /proc/self/mountinfo | grep ' / '
14 0 31:9 / / ro,relatime - jffs2 /dev/root ro
```

ข้อทดสอบที่ทำ:

```sh
mount -o remount,rw /
mount -t jffs2 -o remount,rw /dev/mtdblock9 /
/bin/busybox mount -o remount,rw /
echo $?            # ได้ 0 ทุกครั้ง
grep ' / ' /proc/mounts   # ยังเป็น ro เหมือนเดิม
echo test > /etc/rcS.d/zztest   # Read-only file system
```

ดังนั้น **ไม่สามารถเพิ่ม `/etc/rcS.d/S99...`** ได้โดยตรง

Partition ที่เขียนได้:

```text
/dev/mtdblock3 -> /tagparam        rw
/dev/mtdblock5 -> /userconfig      rw
/dev/mtdblock6 -> /usr/local/ct    rw
/dev/mtdblock10 -> /Plugin         rw
/dev/mtdblock11 -> /Pluginlog      rw
/dev/mtdblock4 -> /wlan            rw
tmpfs -> /var, /upgtempfile, /mnt  rw (หายหลัง reboot)
```

### 1.2 CPU / binary compatibility

- `ARMv7 Processor rev 1 (v7l)` **ไม่มี `vfp`**
- BusyBox แบบ hard-float (`e_flags 0x5000400`) → `Illegal instruction`
- BusyBox Debian **armel** (`e_flags 0x5000200`) → ใช้ได้ปกติ

---

## 2. ทำไม firmware DHCP ถึงไม่ทำงาน

### 2.1 ไม่มี DHCP client binary

```sh
ls /bin | grep -i dhcp
ls /sbin | grep -i dhcp
ls /usr/bin | grep -i dhcp
find / -name '*dhcp*' 2>/dev/null
# ไม่มีผลลัพธ์เลย
```

ใน `cspd.bin` มีการอ้างอิง `/bin/dhcpc` แต่ไฟล์ไม่มีอยู่จริง:

```text
paed,dhcps,webd,tr069,httpd,/var/cpeserver,upnpigdd,dnsmasq,dbd,pppd,br2684ctl,dipc,msntp,vsftpd,/bin/dhcpc,upnpd
```

### 2.2 DB ไม่ถูกแปลงเป็น interface

หลัง reboot (แม้จะ set ค่าแล้ว):

```text
WANCD 0 Status=0 RealIFName=""
DHCP4CInfo CLIENT3 Status=1 DHCPStatus=0
DHCPDiscoverNum=0 DHCPOfferNum=0 DHCPRequestNum=0 DHCPAckNum=0
```

```text
ifconfig eth3
eth3 Link encap:Ethernet HWaddr <WAN_MAC>
      BROADCAST MULTICAST MTU:2000 Metric:1
      RX packets:... TX packets:0
      (ไม่มี inet addr)

route -n
192.168.1.0 0.0.0.0 255.255.255.0 U 0 0 0 br0
```

### 2.3 ตาราง DB ที่เกี่ยวข้อง

| ตาราง | ค่าสำคัญ |
|---|---|
| `EthPortConfProduct` | row3 `IFName=eth3`, `UpStream=1`, `AliasName=ETH_WAN` |
| `EthLink` | row2 `ViewName=DEV.ETH.LINK3`, `LowerLayers=DEV.ETH.IF4`, `WanLanPrority=2` |
| `MultiUplink` | row0 `IF_ID=DEV.ETH.IF4`, `NeedPowerOp=0` |
| `WAND` | row0 `WANDType=1`, `EthInterface=DEV.ETH.LINK3`, `PONOptical=""` |
| `WANCD` | row0 `LinkType=1`, `Enabled=1`, `EthInterface=DEV.ETH.LINK3` |
| `WANCIP` | row0 `AddressingType=0`, `DHCPClient=DEV.V4DP.CLIENT3`, `IPInterface=DEV.IP.IF5` |
| `IPInterface` | row4 `WanLanPrority=1`, `IsDefGWv4=1`, `IsNat=1`, `V4Status=0` |
| `IPv4Address` | row1 `DEV.IP.IF5.V4ADDR1`, IP ถูก set แต่ `Status=0` |
| `DHCP4CInfo` | row2 `Enable=1`, `Status=1`, `DHCPStatus=0` |
| `WanMode` | `Mode=2`, `AutoDefMode=2` (ยังไม่ทราบความหมาย) |

สิ่งที่น่าสงสัย: `EthLink 2 WanLanPrority=2` และ `InterfaceStatus 7 WanLanPrority=2` ค่า `2` ดูเหมือนจะหมายถึง LAN ฝั่ง firmware ยังจัด `eth3` เป็น LAN อยู่แม้ `UpStream=1` จะถูก set แล้วก็ตาม

---

## 3. ปัญหา policy routing

firmware mangle frame จาก LAN ด้วย fwmark `0x1`–`0x5` แล้วมี rule ไป `table.DEV.IP.IF1` ซึ่งมี `default dev br0` → แพ็กเก็ตจาก LAN ไม่ไปทาง WAN แม้จะมี default route ผ่าน `eth3`

แก้ชั่วคราวด้วย:

```sh
for p in 90 91 92 93 94; do ip rule del pref $p 2>/dev/null; done
ip rule add pref 90 fwmark 0x1/0xff lookup main
ip rule add pref 91 fwmark 0x2/0xff lookup main
ip rule add pref 92 fwmark 0x3/0xff lookup main
ip rule add pref 93 fwmark 0x4/0xff lookup main
ip rule add pref 94 fwmark 0x5/0xff lookup main
```

ผล: PC `<PC_LAN_IP>` ping `8.8.8.8` ผ่าน `<OLD_LAN_IP>` สำเร็จ

---

## 4. การตามหา boot hook

### 4.1 rcS

`/etc/init.d/rcS` (ro) มี hook ที่เขียนได้แค่สองจุด:

```sh
if [ -f /userconfig/ttyredir.cfg ]; then
        iParm=$(cat /userconfig/ttyredir.cfg)
        redir -l 10 -f $iParm &
        rm -rf /userconfig/ttyredir.cfg
fi

if [ -f /userconfig/broadpeak/nanocdn.conf ]; then
        rm -rf /userconfig/broadpeak
fi
```

และ:

```sh
if [ ! -f /userconfig/sctypech ]; then
        pc&
fi
```

- `ttyredir.cfg` → expanding `$iParm` ไม่เกิด shell injection (word splitting เฉพาะตอนรัน `redir`)
- `sctypech` → ถ้ามีไฟล์นี้ `pc` จะไม่ start (ทำให้ web/telnet หาย) → ไม่ใช้

นอกจากนี้ rcS โหลด DB จาก:

```text
/userconfig/cfg/db_default_cfg.xml
/userconfig/cfg/db_backup_cfg.xml
/userconfig/flag_type
```

ไฟล์เหล่านี้ถูกเขียน/อ่านโดย cspd ไม่ใช่ shell script

### 4.2 rcS.d

```sh
grep -rn 'user\|bak\|source\|\. ' /etc/rcS.d
# /etc/rcS.d/S99modules:2:# add user-defined startup scripts here
```

แต่ `/etc/rcS.d/S99modules` อยู่บน rootfs ro ไม่แก้ได้ มีแค่ backup `/userconfig/S99modules.bak` ที่ไม่มีใครอ่านตอน boot

### 4.3 ไบนารี/ของอื่นที่ตรวจแล้ว

| ของที่ตรวจ | ผล |
|---|---|
| `grep -rn userconfig /etc /bin /sbin /usr/bin` | เฉพาะ rcS, ไม่มีสคริปต์ใน userconfig ถูก source |
| `grep -a -o 'S99modules.bak' /bin/* /sbin/* ...` | ไม่มี reference |
| `grep -a -o 'homeshield-boot.sh' ...` | ไม่มี reference |
| `grep -a -o '/Plugin...' /bin/* ...` | มีแต่ `/Pluginlog` ใน cspd |
| `grep -a -o '/usr/local/ct...' ...` | ไม่มี |
| `grep -a -o 'usrcfgExt' ...` | cspd ใช้สำหรับ `LanDevDHCPSource` / region config ไม่ใช่ shell |
| `sendcmd -pc show` | program ถูก start โดย `pc` / `cspd_misc` ไม่มีช่องเพิ่ม arbitrary command |
| `sendcmd -pc` help | ไม่มีคำสั่ง start arbitrary program |
| `sendcmd 1 integrate` | มีแค่ `wancstate` |
| `sendcmd 1 cmd_param_mgr` | ไม่มี output |

### 4.4 CMDPARAMINFO — boot hook ที่ใช้งานได้จริง

ตารางมี field: `ViewName, CmdName, CmdInfo, TimeType, Timer, TimeCount, CmdFlag`

#### กลไกใน cspd (`cspd_elf.bin`)

| symbol / address | หน้าที่ |
|---|---|
| `CmdParamModuleInit` `0x6e220` | `OssCreateSubProc("cspd.cspd.cmd_param_mgr","cmd_param_mgr",0,0)` + `OssAttachEvHandler(name, table@0x30652c, 3)` |
| event table `0x30652c` | `0x1100`→`CmdParamPowerOn` (`0x6e538`), `0x1103`→`CmdParamStart` (`0x6e3f8`), `0x1154`→`CmdParamTimerNotLoopMsg` (`0x6e264`) |
| `CmdParamPowerOn` | `NEXT_STATE(1)` |
| `CmdParamStart` | `memset` view 0x528, `dbAPILstView("CMDPARAMINFO","DEV",...)`, ต่อแถว: `TimeType==1` → `SET_LOOP_TIMER(0x64,4)`, `TimeType==0` → `PcStartProgram(CmdName, CmdInfo, 0, 0)` |
| `CmdParamTimerNotLoopMsg` | `dbAPIQryView` เฉพาะ `TimeType==1`, นับ `Timer`/`TimeCount`, ครบแล้วเรียก `PcStartProgram` |
| `PcStartProgram` (cspd `0x16e84` → liboss `0xdd78`) | ส่ง message ให้ `pc` |
| `csp_exec_cmd` (pc `0xbd9c`) | `vfork()` + `execl("/bin/sh","sh","-c",CmdInfo)` |

#### เงื่อนไขที่ทำให้แถว "มองเห็น"

`dbAPILstView` → `dbViewGetList` (`libdb.so`) จะ format field `ViewName` ของแต่ละแถว แล้วเทียบกับ domain ที่ส่งเข้ามา (`"DEV"`) แบบ prefix
แถวที่ `ViewName` ไม่ขึ้นต้นด้วย `DEV` (เช่น `wanup`, `bootmark`) จะถูกข้าม → `PcStartProgram` ไม่ถูกเรียก

ค่าที่ใช้ได้:

```sh
sendcmd 1 DB addr CMDPARAMINFO
sendcmd 1 DB set CMDPARAMINFO 0 ViewName  DEV.CMDPARAMINFO0
sendcmd 1 DB set CMDPARAMINFO 0 CmdName   /userconfig/boot_hook.sh
sendcmd 1 DB set CMDPARAMINFO 0 CmdInfo   /userconfig/boot_hook.sh
sendcmd 1 DB set CMDPARAMINFO 0 TimeType  0
sendcmd 1 DB set CMDPARAMINFO 0 Timer     0
sendcmd 1 DB set CMDPARAMINFO 0 TimeCount 0
sendcmd 1 DB set CMDPARAMINFO 0 CmdFlag   0
sendcmd 1 DB save
reboot
```

#### ข้อจำกัดที่เจอระหว่างทดสอบ

1. **`csp_exec_cmd` มี timeout สั้น** — หลัง `vfork()` จะ `waitpid(WNOHANG)` เป็นลูป (~800 รอบ) แล้ว `kill(pid, 9)`
   ถ้า hook รันนานเกิน ~15–20 วินาทีจะถูกฆ่า (`/var/tmp/cmdparam_hook` มีแค่บรรทัดแรก)
   → `boot_hook.sh` ต้อง `nohup /userconfig/boot_hook.sh worker </dev/null >/var/tmp/boot_worker.log 2>&1 &` แล้ว `exit 0`
2. **`/bin/sh` ของ firmware ปิด math support** — `n=$((n+1))` ทำให้ `syntax error: you disabled math support for $((arith))` และ script ตายทั้งไฟล์
   → ใช้ `/userconfig/busybox_zte seq 1 120` ใน `for` แทน
3. **`sendcmd 1 wlan_mgr apcli 1` = reload STAProfile** — ถ้าเรียกซ้ำทุก ~5 วินาทีจะ reset FSM และ associate ไม่สำเร็จ
   → เรียก `apcli on` + `apcli 1` ครั้งเดียว แล้วรอ 20–40 วินาที
4. **`/usr/bin/timeout` เป็น BusyBox 1.17** — ใช้ `timeout -t 5 ...` ไม่ใช่ `timeout 5 ...`

#### หลักฐานว่า hook ทำงาน

หลัง reboot (ด้วยแถว `ViewName=DEV.CMDPARAMINFO0`):

```text
/var/tmp/cmdparam_hook  ->  CMDPARAM_HOOK Thu Jan  1 00:00:27 UTC 1970
/var/tmp/wan_up.log     ->  wan_up done (apcli5g0) ...
ifconfig apcli5g0       ->  inet addr:<STA_IP>/24
ip route                ->  default via <UPSTREAM_GW> dev apcli5g0
(จาก PC LAN3) tracert 1.1.1.1
                        ->  hop1 <LAN_IP> (ONT), hop2 <UPSTREAM_GW> (AP), hop3 <ISP_GW>
```

หลัง reboot ใช้เวลา ~1–2 นาทีจน WAN พร้อม (`worker: assoc retry=N` แล้ว `worker: wan_up done`)

> ก่อนแก้ `ViewName` เป็น `DEV.*` แถวถูกบันทึกอยู่ (`sendcmd 1 DB p CMDPARAMINFO` เห็น) แต่ `/var/tmp/cmdparam_hook` ไม่ถูกสร้าง — ยืนยันว่าเป็นปัญหาที่ filter ไม่ใช่การ save

### 4.5 DNS landing page / DHCP DNS

เมื่อ firmware คิดว่า WAN (PON) ล่ม จะเปิด captive portal:

| หลักฐาน | ค่า |
|---|---|
| `/var/tmp/deceive.conf` | `Enable 1`, `IPv4Addr 10.10.10.10`, `IPv6Addr ::` |
| DNS query ผ่าน `<LAN_IP>` | `www.google.com A 10.10.10.10`, `AAAA ::` |
| `iptables -t nat -L PREROUTING` | DNAT `tcp 80/443`, `udp 53` → `<LAN_IP>` (`match:LANDEV`) |
| `/var/tmp/aistemplog.txt` | `|dnsmasq|bind interface socket failed 99` (Cannot assign requested address) |

ปิด landing page:

```sh
sendcmd 1 DB set DnsLandingPage 0 Enable 0
sendcmd 1 DB save
```

หลัง reboot: `deceive.conf` ไม่ถูกสร้าง, DNAT หาย, DNS ไม่ตอบ `10.10.10.10` แล้ว

เนื่องจาก dnsmasq ยัง bind ไม่ได้ (พยายาม bind address ของ WAN ที่ไม่มี) จึงให้ DHCP
แจก DNS สาธารณะโดยตรง:

```sh
sendcmd 1 DB set DHCP4sPool 0 DnsServerSource 1
sendcmd 1 DB set DHCP4sPool 0 DNSServers1 1.1.1.1
sendcmd 1 DB set DHCP4sPool 0 DNSServers2 9.9.9.9
sendcmd 1 DB set DHCP4sPool 0 MinAddress <DHCP_START>
sendcmd 1 DB set DHCP4sPool 0 MaxAddress <DHCP_END>
sendcmd 1 DB set DHCP4sPool 0 SubnetMask 255.255.255.0
sendcmd 1 DB set DHCP4sPool 0 IPRouters <LAN_IP>
sendcmd 1 DB save
sendcmd 1 dhcps get partrst
```

`DB set` อย่างเดียวไม่พอ: pool ใน memory (`sendcmd 1 dhcps ippool`) ยังเป็นค่าเก่า
จนกว่าจะ `get partrst` หรือ reboot

ผลทดสอบ DHCP จริง (สลับ PC เป็น DHCP ชั่วคราว):

```text
IPAddress      = <DHCP_START>/24 (Dhcp)
DNS Servers    = 1.1.1.1, ...
```

pool อยู่ในตาราง `DHCP4sPool` (view `DEV.V4DP.Sr.Pl1`) — ไม่ใช่ `DHCP4sServer`
field สำคัญ: `DnsServerSource`, `DNSServers1/2/3`, `MinAddress`, `MaxAddress`,
`IPRouters`, `SubnetMask`

### 4.6 WiFi WAN TCP block (JJ-5G)

หลัง associate กับ `JJ-5G` (AIS guest WiFi):

- `ping 192.168.1.1` / `8.8.8.8` ผ่าน
- TCP ไป `192.168.1.1:80/443/22/53` timeout ทุกพอร์ต
- `conntrack` แสดง `SYN_SENT [UNREPLIED]` แม้แต่ TCP จาก ONT เอง
- จากฝั่ง LAN ที่อนุญาต (ผ่าน router ผู้ใช้ `<USER_GW>`) → `192.168.1.1:80` ได้ HTTP 200

→ AP บล็อก TCP สำหรับ WiFi client (guest/captive) แต่ปล่อย ICMP/DNS
→ WiFi WAN ใช้ไม่ได้; ต้องใช้ LAN4 หรือ SSID หลักของ router ผู้ใช้

สถานะปิดบนเครื่องทดสอบ:

```sh
sendcmd 1 wlan_mgr apcli off
ifconfig apcli5g0 down
sendcmd 1 DB delr CMDPARAMINFO 0
sendcmd 1 DB save
```

---

## 5. สิ่งที่ลองแล้วและผล

| การทดสอบ | ผล |
|---|---|
| เปลี่ยน region `63→198` | สำเร็จ ปลดข้อจำกัด shell |
| telnet `<root>/<root-password>` | สำเร็จ ต่อเนื่องหลัง reboot |
| web `<admin>/<web-password>` | สำเร็จ (`admin/admin` ใช้ไม่ได้) |
| `EthPortConfProduct 3 UpStream 1` | สำเร็จ `eth3` ออกจาก `br0` |
| `WAND 0 WANDType 1` | reboot แล้ว `eth3` ยังไม่มี IP/route |
| `InterfaceStatus 7/16/32 WanLanPrority=1` | reboot แล้วค่ากลับไป `2` |
| `WANCD 0 RealIFName=eth3 Status=1` + `killall cspd` | DHCP counter ยังเป็น 0 |
| `IPv4Address` static IP + `PRoute` | ไม่ถูก apply |
| `cmapidbg addtestwandhcp` | ไม่มี output |
| BusyBox armel `udhcpc` | **ได้ lease และ NAT/policy route ทำงาน** |
| ย้ายสายไปพอร์ตอื่น | ไม่ช่วย เพราะไม่มี WAN RJ45 แยก |

---

## 6. หลักฐานไฟล์ (local)

ไฟล์ผลลัพธ์ทั้งหมดอยู่ที่ `C:\Users\Administrator\AppData\Local\Temp\opencode\zte\` (ไม่ได้รวมใน repo เพราะมีข้อมูลเฉพาะเครื่อง) เช่น:

- `after_wandtype.u8` — ผลหลังเปลี่ยน `WANDType`
- `db_now.u8` — DB หลักหลัง reboot
- `ifdb.u8` — `InterfaceStatus` / `IPInterface`
- `iprule.u8` — policy routing เดิม
- `hooks4.u8` — หลักฐานไม่มี hook ใน `/userconfig`
- `cmdparam3.u8`, `cmdmod2.u8` — การสืบค้น `CMDPARAMINFO` / `integrate`
- `mounts99.u8`, `cmd5.u8`, `cmd6.u8` — rootfs ro / remount ไม่สำเร็จ

---

## 7. WiFi WAN (ทางเลือกที่ใช้จริงตอนนี้)

### 7.1 ค้นหา interface ของ STA

```sh
ifconfig -a | grep apcli
iwconfig apcli0
iwconfig apcli5g0
```

พบ:

```text
apcli0    HWaddr <APCLI0_MAC>   Mode:Managed  Not-Associated
apcli5g0  HWaddr <APCLI5G_MAC>  Mode:Managed  Not-Associated
```

ตาราง DB ที่เกี่ยวข้อง:

```text
STAIF      0 ApCliIfName0=apcli0 ApCliIfName1=apcli5g0 Enable=0
STAProfile 0 CardBind=1 Valid=0
STAProfile 1 CardBind=2 Valid=0
```

`CardBind=1` → `apcli0` (2.4 GHz), `CardBind=2` → `apcli5g0` (5 GHz)

### 7.2 สแกน 5GHz

`iwlist` / `iwpriv get_site_survey` ใช้ไม่ได้:

```text
iwlist apcli5g0 scan        -> Operation not supported
iwpriv apcli5g0 get_site_survey -> Segmentation fault
```

คำสั่งที่ใช้ได้เป็นของ cspd:

```sh
sendcmd 1 wlan_mgr show wifiscan 1
sendcmd 1 wlan_mgr show wifiget 1
```

ผล: พบ AP 5 GHz หลายตัว (redact SSID/BSSID ทั้งหมด) ตัวที่เลือกเป็น WPA2-PSK/AES, 80 MHz, channel `<CHANNEL>`, สัญญาณดี

### 7.3 ตั้งค่า STA ให้ติด AP

```sh
sendcmd 1 DB set STAProfile 1 ESSID <SSID>
sendcmd 1 DB set STAProfile 1 BSSID <AP_BSSID>
sendcmd 1 DB set STAProfile 1 AuthMode 3
sendcmd 1 DB set STAProfile 1 EncrypType 2
sendcmd 1 DB set STAProfile 1 WPAPSK <WIFI_PASSWORD>
sendcmd 1 DB set STAProfile 1 Channel <CHANNEL>
sendcmd 1 DB set STAProfile 1 CardBind 2
sendcmd 1 DB set STAProfile 1 Valid 1
sendcmd 1 DB set STAIF 0 Enable 1
sendcmd 1 DB save
sendcmd 1 wlan_mgr apcli on
sendcmd 1 wlan_mgr apcli 1
```

ตรวจสอบ:

```sh
iwconfig apcli5g0
sendcmd 1 wlan_mgr show staConnectStatus 1
sendcmd 1 wlan_mgr show assochistory 1
```

ผล: `ESSID:<SSID>`, `Access Point: <AP_BSSID>`, `status online`, EAPOL handshake สำเร็จ

หมายเหตุ: `STAIF Enable` บางครั้งถูก cspd รีเซ็ตเป็น `0` เอง → ต้องเช็คและเซตใหม่หลังทดสอบ association หลายรอบ

### 7.4 ปัญหา subnet ชนกัน

AP ต้นทางใช้ `192.168.1.0/24` และ gateway `.1` ซึ่งตรงกับ IP LAN เดิมของ ONT → เกิด:

- `arp -a` บน PC ชี้ `<OLD_LAN_IP>` ไป MAC ของ AP ต้นทาง
- TCP/23 ไป `.1` timeout (web/80 ยังติดเพราะ AP เปิด web ด้วย)
- cspd ยังเอา `apcli5g0` เข้า `br0` อัตโนมัติ → ยิ่งทำให้ชน

แก้ไข:

```sh
sendcmd 1 DB set IPv4Address 0 IPAddress <LAN_IP>
sendcmd 1 DB save
ifconfig br0 <LAN_IP> netmask <LAN_MASK>
brctl delif br0 apcli5g0
```

กู้ telnet ตอนหลุด (รัน elevated บน PC):

```powershell
arp -s <OLD_LAN_IP> <ONT_BR0_MAC>
```

### 7.5 DHCP และผลลัพธ์สุดท้าย

`udhcpc` ที่รันด้วย BusyBox armel ได้ lease ช้ากว่าที่คาด (ตอนแรกขึ้น `no lease, forking to background` แล้วค่อยได้ IP ภายหลัง):

```text
apcli5g0  inet addr:<STA_IP>  Mask:<LAN_MASK>
default via <UPSTREAM_GW> dev apcli5g0
WAN up: <STA_IP> gw=<UPSTREAM_GW> dns=<UPSTREAM_GW>
```

ต้องเพิ่ม policy rule เพราะ firmware ยังมี rule เดิมที่ mangle LAN ไป `table.DEV.IP.IF1`:

```sh
for p in 90 91 92 93 94; do ip rule del pref $p 2>/dev/null; done
ip rule add pref 90 fwmark 0x1/0xff lookup main
ip rule add pref 91 fwmark 0x2/0xff lookup main
ip rule add pref 92 fwmark 0x3/0xff lookup main
ip rule add pref 93 fwmark 0x4/0xff lookup main
ip rule add pref 94 fwmark 0x5/0xff lookup main
ip route flush cache
```

ผลทดสอบ:

```text
ping จาก ONT source <LAN_IP> -> 8.8.8.8 : 3/3  (~10 ms)
ping จาก PC <PC_LAN_IP>      -> 8.8.8.8 : 3/3  (~10 ms)
telnet <LAN_IP> จาก LAN3      : สำเร็จ
DNS A www.google.com          : สำเร็จ
```

`wan_up.sh` / `udhcpc.script` ใน repo ถูกปรับให้ใช้ `WANIF=${WANIF:-apcli5g0}` และapply rule/ถอด bridge ทุกครั้งที่ได้ lease
