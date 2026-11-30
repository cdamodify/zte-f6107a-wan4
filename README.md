# ZTE F6107A (AIS) — WAN เป็น DHCP client แบบ Routed/NAT

> **สถานะ: ใช้งานได้แล้ว (ต้องรันสคริปต์ด้วยมือหลัง reboot)**<br>
> WAN ปัจจุบันคือ Wi-Fi client `apcli5g0` (5 GHz) ได้ IP แบบ DHCP จาก AP ต้นทาง แล้ว NAT ออกให้ PC บน LAN3<br>
> ทางเลือกเดิมคือ LAN4 (`eth3`) ใช้สคริปต์ชุดเดียวกันได้โดยเปลี่ยน `WANIF`<br>
> ยัง **ไม่พบ boot hook** ที่เขียนได้ → ต้องรัน `/userconfig/wan_up.sh` เองทุกครั้งหลัง reboot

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

> ทำซ้ำหลัง reboot ทุกครั้งจนกว่าจะพบ boot hook ถาวร

### 1. เตรียมไฟล์บน ONT (ทำครั้งเดียว)

| ไฟล์ | ใช้ทำอะไร |
|---|---|
| `busybox_zte` | BusyBox **armel** ที่ใช้รัน `udhcpc` |
| `udhcpc.script` | ตั้ง IP/route/DNS/NAT/policy หลังได้ lease |
| `wan_up.sh` | สคริปต์หลัก: ถอด apcli ออกจาก bridge + policy route + เริ่ม DHCP |

ตัวอย่าง push ผ่าน TFTP (จาก PC):

```bash
python tools/tftp_rrq.py ./payload 6974
```

บน ONT:

```sh
curl --tftp-no-options -s -o /userconfig/busybox_zte tftp://<PC_IP>:6974/busybox_armel
curl --tftp-no-options -s -o /userconfig/udhcpc.script tftp://<PC_IP>:6974/udhcpc.script
curl --tftp-no-options -s -o /userconfig/wan_up.sh    tftp://<PC_IP>:6974/wan_up.sh
chmod +x /userconfig/busybox_zte /userconfig/udhcpc.script /userconfig/wan_up.sh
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

## การตั้งค่า DB ที่ค้างอยู่

ค่าต่อไปนี้ถูก `sendcmd 1 DB save` ไว้แล้ว:

```text
IPv4Address 0 IPAddress=<LAN_IP> SubnetMask=<LAN_MASK>

STAIF 0 Enable=1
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

แถวที่เพิ่มเพื่อทดสอบ hook และยังไม่ได้ผล (ควรลบออกถ้าไม่ต้องการ):

```text
CMDPARAMINFO 0 ViewName=bootmark CmdName=/userconfig/bootmark.sh TimeType=1 Timer=1 TimeCount=1 CmdFlag=1
```

คำสั่งลบ:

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
│   └── udhcpc.script         # notify script ของ udhcpc
└── tools/
    ├── shf.py                # รันคำสั่ง shell ผ่าน telnet จากไฟล์คำสั่ง
    └── tftp_rrq.py           # TFTP RRQ server สำหรับ push ไฟล์เข้า ONT
```

---

## สิ่งที่ยังติดอยู่ / แผนต่อไป

1. **หา boot hook ที่ writable จริง** — ตรวจ `/Plugin`, `/usr/local/ct`, `/tagparam/paramtag`, `pc_startproc_list`, `usrcfgExt` ให้ครบทุก reference
2. **ทำให้ STA ถูก bring up โดย firmware** — ตอนนี้ `STAIF Enable=1` ช่วย associate ได้ แต่ยังต้องรัน `udhcpc` เอง
3. **แทนที่ `/bin/dhcpc` ด้วย bind mount ตอน boot** — ถ้าหา hook ได้จะเลิกพึ่งสคริปต์ภายนอก
4. **แก้ rootfs ให้ rw** — `mount -o remount,rw` คืนค่า 0 แต่ไม่เปลี่ยน mount flag
5. **ยอมรับรัน `/userconfig/wan_up.sh` ด้วยมือหลัง reboot** — ทางเลือกนี้ใช้งานได้แล้ว

---

## ข้อควรระวัง

- อย่า flash firmware หรือเขียน `/dev/mtd*` โดยไม่มี backup และไม่มี serial console
- `sendcmd 1 DB set ...` พิมพ์ตารางทั้งตารางทุกครั้ง ผลลัพธ์มีขนาดใหญ่ ควร redirect ไปไฟล์
- cspd จะเอา `apcli5g0` เข้า `br0` ทุกครั้งที่ STA enable → ต้อง `brctl delif` ถ้าต้องการ routed/NAT
- ถ้า AP ต้นทางใช้ subnet เดียวกับ LAN ONT ให้เปลี่ยน IP LAN ก่อน มิฉะนั้น telnet/web จะถูก gateway ตัวอื่นแย่ง
- การ `killall cspd` อาจทำให้ web/telnet หายชั่วคราว จนกว่า `pc` จะ restart process
- repo นี้เป็นเอกสารวิจัย **ไม่ใช่ firmware ที่พร้อม install** — ใช้ด้วยความเสี่ยงของคุณเอง
- อย่า commit รหัสผ่านจริง / serial / MAC / SSID / IP จริงลง public repo
