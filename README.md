# ZTE F6107A (AIS) — WAN เป็น DHCP client แบบ Routed/NAT

> **สถานะ: ปิด WiFi WAN (`apcli5g`) แล้ว** — AP ต้นทาง `JJ-5G` (AIS guest WiFi) บล็อก TCP สำหรับ WiFi client (ICMP ผ่าน แต่ TCP/HTTP ไม่ผ่าน)<br>
> boot hook (`CMDPARAMINFO`) ถูกถอดออกแล้ว; LAN3 (`<LAN_IP>`) ยังใช้จัดการเครื่องได้ปกติ<br>
> ทางเลือกที่ใช้ได้: ต่อ LAN4 (`eth3`) เข้า router ของผู้ใช้ แล้วรัน `WANIF=eth3 /userconfig/wan_up.sh`<br>
> ทางเลือก WiFi: ต่อ STA ไปยัง SSID หลักของ router ผู้ใช้ (ไม่ใช่ guest ของ AIS)

ชื่อ repo ยังเป็น `wan4` เพราะเป็นจุดเริ่มต้นของการสืบค้น แต่ตอนนี้ใช้ WiFi เป็น WAN หลักแล้ว

Repositori นี้เป็นบันทึกการสืบค้น / reverse engineering ของ ONT รุ่น F6107A (AIS, Thailand) เพื่อทำให้ WAN เป็น DHCP client แบบ routed + NAT โดยไม่ย้ายสาย และยังคงเข้าถึง web/telnet/root จาก LAN3 ได้

---

## สารบัญ

- [เป้าหมาย](#เป้าหมาย)
- [ข้อมูลอุปกรณ์](#ข้อมูลอุปกรณ์)
- [Mapping พอร์ตและ interface](#mapping-พอร์ตและ-interface)
- [สิ่งที่ทำได้แล้ว](#สิ่งที่ทำได้แล้ว)
- [ปัญหาการชน subnet](#ปัญหาการชน-subnet)
- [วิธีใช้งาน](#วิธีใช้งาน)
- [การตั้งค่า DB ที่ค้างอยู่](#การตั้งค่า-db-ที่ค้างอยู่)
- [โครงสร้างไฟล์](#โครงสร้างไฟล์)
- [สิ่งที่ยังติดอยู่ / แผนต่อไป](#สิ่งที่ยังติดอยู่--แผนต่อไป)
- [ข้อควรระวัง](#ข้อควรระวัง)

---

## เป้าหมาย

| รายการ | รายละเอียด |
|---|---|
| WAN | DHCP client แบบ routed + NAT (ปัจจุบันคือ `apcli5g0`, สำรองคือ `eth3`) |
| ไม่ย้ายสาย | ใช้ WiFi สำหรับ WAN หรือสายเดิมที่เสียบอยู่ที่ LAN4 |
| Management | PC บน LAN3 (`eth2`) เข้า web/telnet/root ได้หลัง reboot |
| Shell | รักษา root shell ให้ใช้งานได้ต่อเนื่อง |
| ข้อจำกัดเดิม | WAN เดิมของเครื่องคือ PON และ AIS UI ซ่อนหน้า WAN config |

---

## ข้อมูลอุปกรณ์

| รายการ | ค่า |
|---|---|
| รุ่น | ZTE F6107A (AIS) |
| Firmware | `V9.0.10P2N14D` |
| U-Boot | `V9.0.10P10N6` |
| Kernel | `Linux 4.1.25`, `ARMv7 Processor rev 1 (v7l)` |
| หน่วยความจำ | 256 MB |
| IP management | `<LAN_IP>/24` บน `br0` (ตัวอย่างเอกสาร: `192.0.2.1/24`) |
| CPU features | **ไม่มี VFP** → ต้องใช้ binary แบบ **armel** (`e_flags 0x5000200`) |
| Serial / MAC | ถูกปิดบังไว้ในเอกสารสาธารณะนี้ |

> **ข้อมูลละเอียดอ่อนถูก redact** — อย่าใส่ serial, MAC จริง, SSID, รหัสผ่าน WiFi, หรือ IP จริงของคุณลง repo สาธารณะ

### การเข้าถึง

| บริการ | ผู้ใช้ | รหัสผ่าน |
|---|---|---|
| telnet | `root` | `<root-password>` |
| web | `admin` | `<web-password>` |

หมายเหตุ:
- หลัง telnet เข้ามาจะมี menu `[1~4]` → กด `Ctrl+C` เพื่อเข้าสู่ root shell
- region เดิม `63` ถูกเปลี่ยนเป็น `198` เพื่อปลดข้อจำกัด shell
- `admin`/`admin` **ไม่ใช้ได้** กับ web ของ firmware นี้

---

## Mapping พอร์ตและ interface

| หน้าเครื่อง / ระบบ | Linux interface | DB view | หมายเหตุ |
|---|---|---|---|
| LAN1 | `eth0` | `DEV.ETH.IF1` | อยู่ใน `br0` |
| LAN2 | `eth1` | `DEV.ETH.IF2` | อยู่ใน `br0` |
| LAN3 | `eth2` | `DEV.ETH.IF3` | อยู่ใน `br0` — **management หลัก** |
| LAN4 | `eth3` | `DEV.ETH.IF4` | ออกจาก `br0` แล้ว สำรองเป็น WAN |
| WiFi 2.4G client | `apcli0` | `DEV.WIFI.STAIF1` | สำรอง |
| WiFi 5G client | `apcli5g0` | `DEV.WIFI.STAIF1` | **WAN ปัจจุบัน** |
| PON | `pon` | `DEV.OPTICAL.IF1` | WAN เดิม ถูกปลดออกจาก DB |

หลัง reboot `br0` มีสมาชิก: `eth0 eth1 eth2 nbif0 wlan0 wlan5`<br>
cspd จะเอา `apcli5g0` เข้า `br0` อัตโนมัติตอน STA enable → สคริปต์จะ `brctl delif br0 apcli5g0` ให้ทุกครั้ง

---

## สิ่งที่ทำได้แล้ว

1. **root shell ถาวร** — telnet `root` ใช้ได้ต่อเนื่องหลัง reboot
2. **web login** — `admin` ใช้ได้หลัง reboot
3. **เปลี่ยน IP LAN** — `IPv4Address 0 IPAddress=<LAN_IP>` (เดิมเป็น IP อื่นที่ชน AP ต้นทาง) ถูก save ลง DB
4. **สแกน WiFi 5G ได้** — ใช้คำสั่งของ cspd ไม่ใช่ `iwlist`
5. **STA persist** — `STAIF 0 Enable=1`, `STAProfile 1 Valid=1` (5 GHz) ถูก save ลง DB
6. **WiFi Associate สำเร็จ** — `apcli5g0` ได้ `ESSID:<SSID>` และ Associated กับ `<AP_BSSID>`
7. **DHCP client ภายนอกทำงานได้** — BusyBox `udhcpc` (armel) ได้ lease `<STA_IP>/24` และ gateway `<UPSTREAM_GW>`
8. **NAT + forwarding + policy routing ทำงานได้** — PC บน LAN3 ping `8.8.8.8` สำเร็จ (~10 ms)
9. **LAN4 ยังใช้เป็น WAN สำรองได้** — เปลี่ยน `WANIF=eth3` ตอนรันสคริปต์
10. **Boot hook อัตโนมัติ** — `CMDPARAMINFO` + `/userconfig/boot_hook.sh` เรียก `wan_up.sh` เองหลัง reboot (ไม่ต้องรันมือ)

### สแกน WiFi

```sh
sendcmd 1 wlan_mgr show wifiscan 1
sendcmd 1 wlan_mgr show wifiget 1
```

- `cardidx=1` คือ 5 GHz, `cardidx=0` คือ 2.4 GHz
- `iwlist ... scan` และ `iwpriv ... get_site_survey` **ใช้ไม่ได้** บน firmware นี้ (`Operation not supported` / segmentation fault)

### ผลลัพธ์เมื่อรันสคริปต์แล้ว

| รายการ | ค่าที่ได้ |
|---|---|
| IP บน WAN (`apcli5g0`) | `<STA_IP>/24` (ตัวอย่างเอกสาร: `198.51.100.74/24`) |
| Default route | `via <UPSTREAM_GW> dev apcli5g0` |
| DNS | `<UPSTREAM_GW>` |
| NAT | `MASQUERADE out apcli5g0` |
| Forward | `br0 ↔ apcli5g0` |
| ip_forward | `1` |
| rp_filter | `br0 = 0` |
| Policy route | fwmark `0x1`–`0x5` → `lookup main` |

---

## ปัญหาการชน subnet

AP ต้นทางกับ ONT เดิมใช้ subnet เดียวกัน (`192.168.1.0/24`) และ gateway ตัวเดียวกัน (`.1`) → เกิดอาการ:

- PC ถาม ARP หา gateway แล้วได้ MAC ของ AP ต้นทางแทน ONT
- telnet ไป `.1` หมดเวลา (ไปตกที่ AP ที่ไม่เปิด port 23)
- web/ping อาจยังติด เพราะ AP ต้นทางก็เปิด web อยู่เหมือนกัน

**วิธีแก้ที่เลือก:** เปลี่ยน IP LAN ของ ONT ไป subnet อื่น (เอกสารนี้ใช้ `<LAN_IP>` / `192.0.2.1/24`) แล้วตั้ง PC เป็น `<PC_LAN_IP>` / `192.0.2.50`

ถ้าหลุด telnet ไปแล้ว ให้บังคับ ARP บน PC ไป MAC ของ ONT ชั่วคราว:

```powershell
arp -s <OLD_LAN_IP> <ONT_BR0_MAC>
```

(ต้องรัน elevated)

---

## วิธีใช้งาน

> หลัง reboot ระบบรันให้อัตโนมัติผ่าน `/userconfig/boot_hook.sh` แล้ว — หัวข้อนี้ใช้เมื่อต้องการติดตั้งใหม่ รันซ้ำ หรือทดสอบด้วยมือ

### 1. เตรียมไฟล์บน ONT (ทำครั้งเดียว)

| ไฟล์ | ใช้ทำอะไร |
|---|---|
| `busybox_zte` | BusyBox **armel** ที่ใช้รัน `udhcpc` |
| `udhcpc.script` | ตั้ง IP/route/DNS/NAT/policy หลังได้ lease |
| `wan_up.sh` | สคริปต์หลัก: ถอด apcli ออกจาก bridge + policy route + เริ่ม DHCP |
| `boot_hook.sh` | entry point ของ boot hook: รอ STA associate แล้วเรียก `wan_up.sh` |

ตัวอย่าง push ผ่าน TFTP (จาก PC):

```bash
python tools/tftp_rrq.py ./payload 6974
```

บน ONT:

```sh
curl --tftp-no-options -s -o /userconfig/busybox_zte tftp://<PC_IP>:6974/busybox_armel
curl --tftp-no-options -s -o /userconfig/udhcpc.script tftp://<PC_IP>:6974/udhcpc.script
curl --tftp-no-options -s -o /userconfig/wan_up.sh    tftp://<PC_IP>:6974/wan_up.sh
curl --tftp-no-options -s -o /userconfig/boot_hook.sh tftp://<PC_IP>:6974/boot_hook.sh
chmod +x /userconfig/busybox_zte /userconfig/udhcpc.script /userconfig/wan_up.sh /userconfig/boot_hook.sh
```

### 2. รันสคริปต์

```sh
/userconfig/wan_up.sh
```

ใช้ LAN4 แทน:

```sh
WANIF=eth3 /userconfig/wan_up.sh
```

### 3. ตรวจสอบ

```sh
brctl show
ifconfig apcli5g0
/sbin/iwconfig apcli5g0
sendcmd 1 wlan_mgr show staConnectStatus 1
route -n
ip rule
iptables -t nat -L POSTROUTING -n
cat /var/tmp/wan_status
```

จาก PC ที่อยู่ LAN3 (`<PC_LAN_IP>`) ทดสอบ:

```bash
ping 8.8.8.8
nslookup www.google.com
```

---

## Known issue: WiFi WAN (`JJ-5G`) บล็อก TCP

ผลทดสอบบน ONT:

| การทดสอบ | ผล |
|---|---|
| `ping 192.168.1.1` / `8.8.8.8` | ผ่าน |
| TCP ไป `192.168.1.1:80/443/22/53` | timeout ทุกพอร์ต |
| TCP จาก ONT เอง (`conntrack`) | `SYN_SENT [UNREPLIED]` |
| TCP จากฝั่ง LAN ที่อนุญาต (ผ่าน router ผู้ใช้) → `192.168.1.1:80` | HTTP 200 |

สรุป: `JJ-5G` เป็น guest/captive WiFi ของ AIS ที่อนุญาต ICMP/DNS แต่บล็อก TCP
จนกว่าจะ authenticate กับ portal → ใช้เป็น WAN ไม่ได้

ทางออก:
1. ต่อ LAN4 (`eth3`) เข้า LAN ของ router ผู้ใช้ (แนะนำ)
2. ต่อ STA ไปยัง SSID หลักของ router ผู้ใช้ (เช่น `<USER_SSID>`) ไม่ใช่ `JJ-5G`

> สถานะปัจจุบัน: ปิด STA (`STAIF Enable=0`), `apcli5g0` down, ลบแถว `CMDPARAMINFO` แล้ว
> (boot hook จะไม่ทำงานจนกว่าจะเพิ่มแถวกลับ)

---

## Boot hook (CMDPARAMINFO)

cspd มีโมดูล `cmd_param_mgr` ที่อ่านตาราง `CMDPARAMINFO`:

| event | handler | ทำอะไร |
|---|---|---|
| `0x1100` (POWER ON) | `CmdParamPowerOn` | `NEXT_STATE(1)` |
| `0x1103` (START) | `CmdParamStart` | list แถว domain `DEV` → `PcStartProgram(CmdName, CmdInfo, 0, 0)` |
| `0x1154` | `CmdParamTimerNotLoopMsg` | จัดการ timer ของแถว `TimeType=1` |

`PcStartProgram` → `pc` → `csp_exec_cmd()` → `execl("/bin/sh", "sh", "-c", CmdInfo)`

### ข้อจำกัดที่ต้องรู้

1. **`ViewName` ต้องขึ้นต้นด้วย domain** — `CmdParamStart` เรียก `dbAPILstView("CMDPARAMINFO", "DEV", ...)`; แถวที่ `ViewName` ไม่ขึ้นต้นด้วย `DEV` (เช่น `wanup`, `bootmark`) จะถูกข้าม
2. **hook มีเวลาสั้น** — `csp_exec_cmd()` รอแล้ว `kill(pid, 9)` (~15–20 วินาที) ดังนั้น `boot_hook.sh` ต้อง `nohup ... &` worker แล้ว `exit 0` ทันที
3. **`/bin/sh` ปิด math** — ห้ามใช้ `$(( ))` (parse error ทั้งไฟล์); ใช้ `/userconfig/busybox_zte seq` หรือ `expr`
4. **`apcli 1` reset association** — เรียกครั้งเดียวแล้วรอ 20–40 วินาที อย่าเรียกซ้ำทุก 5 วินาที

### Flow ของ `boot_hook.sh`

```text
0x1103 → boot_hook.sh (จบเร็ว)
           └─ nohup boot_hook.sh worker
                ├─ wait wlan_mgr
                ├─ apcli on + apcli 1 (5 GHz)
                ├─ wait associate (iwconfig)
                ├─ wan_up.sh  (delif br0, udhcpc, NAT, policy route)
                └─ guard: ถ้า cspd เอา apcli5g0 กลับเข้า br0 → delif
```

### ผลทดสอบ auto-boot (reboot จริง)

```text
/var/tmp/cmdparam_hook:
  CMDPARAM_HOOK Thu Jan  1 00:00:27 UTC 1970
  worker: wlan_mgr tries=1
  worker: assoc retry=2
  apcli5g0 ... ESSID:"<SSID>" ... Access Point: <AP_BSSID>
  worker: wan_up done ...

/var/tmp/wan_up.log:      wan_up done (apcli5g0)
ifconfig apcli5g0:        inet addr:<STA_IP>/24 ... RUNNING
ip route:                 default via <UPSTREAM_GW> dev apcli5g0
brctl show br0:           apcli5g0 ไม่อยู่ใน bridge
```

หลัง reboot ใช้เวลาประมาณ ~1–2 นาทีจน WAN พร้อม (ขึ้นกับเวลา associate ของ STA)

ทดสอบจาก PC LAN3 โดยบังคับ route ผ่าน ONT:

```text
tracert 1.1.1.1
  1  <LAN_IP>          <- ONT
  2  <UPSTREAM_GW>     <- AP ต้นทาง
  3  <ISP_GW>          <- ออกเน็ต
```

ไฟล์: [`scripts/boot_hook.sh`](scripts/boot_hook.sh)

---

## DNS / Landing page / DHCP DNS

ONT มีพฤติกรรม **captive portal** เมื่อ firmware คิดว่า WAN (PON) ล่ม:

- `/var/tmp/deceive.conf` → `Enable 1`, `IPv4Addr 10.10.10.10`
- dnsmasq ตอบทุกโดเมนเป็น `10.10.10.10` (AAAA เป็น `::`)
- `iptables -t nat PREROUTING` มี DNAT `tcp 80/443` + `udp 53` → `br0`

ปิด landing page:

```sh
sendcmd 1 DB set DnsLandingPage 0 Enable 0
sendcmd 1 DB save
```

หลัง reboot `deceive.conf` จะหายไปและ DNAT จะไม่ถูกติดตั้ง

### ให้ DHCP แจก DNS สาธารณะโดยตรง

dnsmasq ของ ONT อาจ bind ไม่ได้ (`bind interface socket failed errno=99`
เพราะไป bind address ของ WAN ที่ไม่มี) จึงควรให้ DHCP แจก DNS สาธารณะแทน:

```sh
sendcmd 1 DB set DHCP4sPool 0 DnsServerSource 1
sendcmd 1 DB set DHCP4sPool 0 DNSServers1 1.1.1.1
sendcmd 1 DB set DHCP4sPool 0 DNSServers2 9.9.9.9
sendcmd 1 DB set DHCP4sPool 0 MinAddress <DHCP_START>
sendcmd 1 DB set DHCP4sPool 0 MaxAddress <DHCP_END>
sendcmd 1 DB set DHCP4sPool 0 SubnetMask 255.255.255.0
sendcmd 1 DB set DHCP4sPool 0 IPRouters <LAN_IP>
sendcmd 1 DB save

# ให้ dhcps โหลด pool ใหม่ทันที (ไม่ต้อง reboot)
sendcmd 1 dhcps get partrst
```

ตรวจสอบ:

```sh
sendcmd 1 dhcps ippool | grep -E 'start=|end=|GateWay=|dns1=|dns2='
```

ผลที่ได้:

```text
start=<DHCP_START>  end=<DHCP_END>
GateWay=<LAN_IP>
dns1=1.1.1.1  dns2=9.9.9.9
```

> pool เดิมอาจยังเป็น `192.168.1.x` (ค่า default) ต้องแก้เป็น subnet ของ LAN จริง
> ไม่อย่างนั้น DHCP client จะได้ IP ไปชนกับ subnet ของ AP ต้นทาง

---

## การตั้งค่า DB ที่ค้างอยู่

ค่าต่อไปนี้ถูก `sendcmd 1 DB save` ไว้แล้ว:

```text
IPv4Address 0 IPAddress=<LAN_IP> SubnetMask=<LAN_MASK>

DnsLandingPage 0 Enable=0
DHCP4sPool 0 DnsServerSource=1 DNSServers1=1.1.1.1 DNSServers2=9.9.9.9
DHCP4sPool 0 MinAddress=<DHCP_START> MaxAddress=<DHCP_END> IPRouters=<LAN_IP> SubnetMask=255.255.255.0

STAIF 0 Enable=1   # boot_hook.sh เรียก "apcli on" ตั้งเป็น 1 ทุก boot
STAProfile 1 ESSID=<SSID> BSSID=<AP_BSSID> AuthMode=3 EncrypType=2
STAProfile 1 WPAPSK=<WIFI_PASSWORD> Channel=<CHANNEL> CardBind=2 Valid=1

EthPortConfProduct 0 UpStream=0 AliasName=LAN1
EthPortConfProduct 3 UpStream=1 AliasName=ETH_WAN
EthLink 2 LowerLayers=DEV.ETH.IF4
MultiUplink 0 IF_ID=DEV.ETH.IF4
WAND 0 WANDType=1 EthInterface=DEV.ETH.LINK3 PONOptical=""
WANCD 0 EthInterface=DEV.ETH.LINK3 PONOptical="" Enabled=1
WANCIP 0 EthLink=DEV.ETH.LINK3 IPInterface=DEV.IP.IF5 DHCPClient=DEV.V4DP.CLIENT3
Relation 2 Path=DEV.ETH.IF4.DEV.ETH.LINK3.DEV.IP.IF5.DEV.V4DP.CLIENT3
```

แถว boot hook ที่ใช้งานได้:

```text
CMDPARAMINFO 0 ViewName=DEV.CMDPARAMINFO0 CmdName=/userconfig/boot_hook.sh CmdInfo=/userconfig/boot_hook.sh TimeType=0 Timer=0 TimeCount=0 CmdFlag=0
```

> `ViewName` **ต้องขึ้นต้นด้วย `DEV`** (เช่น `DEV.CMDPARAMINFO0`) เพราะ `dbViewGetList()` กรองแถวด้วย prefix ของ domain ที่ `CmdParamStart` ส่งเข้ามา (`"DEV"`)

เพิ่ม/แก้แถว:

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
```

คำสั่งลบ (ถ้าไม่ต้องการ):

```sh
sendcmd 1 DB delr CMDPARAMINFO 0
sendcmd 1 DB save
```

---

## โครงสร้างไฟล์

```text
zte-f6107a-wan4/
├── README.md                 # เอกสารหลัก (ไฟล์นี้)
├── LICENSE                   # MIT License
├── docs/
│   └── INVESTIGATION.md      # บันทึกการสืบค้นเชิงลึก/หลักฐานทั้งหมด
├── scripts/
│   ├── wan_up.sh             # สคริปต์หลัก (WANIF เปลี่ยนได้)
│   ├── boot_hook.sh          # entry point ของ CMDPARAMINFO boot hook
│   └── udhcpc.script         # notify script ของ udhcpc
└── tools/
    ├── shf.py                # รันคำสั่ง shell ผ่าน telnet จากไฟล์คำสั่ง
    └── tftp_rrq.py           # TFTP RRQ server สำหรับ push ไฟล์เข้า ONT
```

---

## สถานะ / แผนต่อไป

- [x] หา boot hook ที่เขียนได้จริง → `CMDPARAMINFO` + `boot_hook.sh`
- [x] ให้ STA associate อัตโนมัติ → `sendcmd 1 wlan_mgr apcli on` + `apcli 1`
- [x] WAN/DHCP/NAT/policy route อัตโนมัติหลัง reboot → `wan_up.sh`
- [x] Management จาก LAN3 ยังใช้ได้หลัง reboot
- [ ] (ทางเลือก) ลดเวลา boot→WAN โดย poll/trigger event ของ wlan_mgr แทนการ sleep
- [ ] (ทางเลือก) watchdog renew DHCP หาก link หลุดนาน
- [ ] (ทางเลือก) ลบแถว/ไฟล์ทดสอบที่ไม่ใช้ เช่น `bootmark.sh`, `192.168.1.x` บน PC

---

## ข้อควรระวัง

- อย่า flash firmware หรือเขียน `/dev/mtd*` โดยไม่มี backup และไม่มี serial console
- `sendcmd 1 DB set ...` พิมพ์ตารางทั้งตารางทุกครั้ง ผลลัพธ์มีขนาดใหญ่ ควร redirect ไปไฟล์
- cspd จะเอา `apcli5g0` เข้า `br0` ทุกครั้งที่ STA enable → ต้อง `brctl delif` ถ้าต้องการ routed/NAT
- ถ้า AP ต้นทางใช้ subnet เดียวกับ LAN ONT ให้เปลี่ยน IP LAN ก่อน มิฉะนั้น telnet/web จะถูก gateway ตัวอื่นแย่ง
- การ `killall cspd` อาจทำให้ web/telnet หายชั่วคราว จนกว่า `pc` จะ restart process
- repo นี้เป็นเอกสารวิจัย **ไม่ใช่ firmware ที่พร้อม install** — ใช้ด้วยความเสี่ยงของคุณเอง
- อย่า commit รหัสผ่านจริง / serial / MAC / SSID / IP จริงลง public repo
