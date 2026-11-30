# ZTE F6107A (AIS) — ใช้ LAN4 เป็น WAN DHCP แบบ Routed/NAT

> **สถานะ: ยังไม่สมบูรณ์ (work-in-progress)**<br>
> ทำให้ LAN4 (`eth3`) เป็น WAN DHCP client + NAT ได้ **เฉพาะตอนรันสคริปต์ด้วยมือ** หลัง reboot ทุกครั้ง<br>
> ยัง **ไม่พบ boot hook** ที่ทำให้สคริปต์รันอัตโนมัติ และ firmware ที่ติดตั้งมา **ไม่มี DHCP client binary** เลย

Repositori นี้เป็นบันทึกการสืบค้น/ reverse engineering ของ ONT รุ่น F6107A (AIS, Thailand) เพื่อเปลี่ยนพอร์ต LAN4 ให้เป็น WAN แบบ routed/NAT โดยไม่ย้ายสาย และยังคงเข้าถึง web/telnet/root จาก LAN3 ได้

---

## สารบัญ

- [เป้าหมาย](#เป้าหมาย)
- [ข้อมูลอุปกรณ์](#ข้อมูลอุปกรณ์)
- [Mapping พอร์ต](#mapping-พอร์ต)
- [สิ่งที่ทำได้แล้ว](#สิ่งที่ทำได้แล้ว)
- [สิ่งที่ยังติดอยู่](#สิ่งที่ยังติดอยู่)
- [วิธีใช้งานชั่วคราว](#วิธีใช้งานชั่วคราว)
- [การตั้งค่า DB ที่ค้างอยู่](#การตั้งค่า-db-ที่ค้างอยู่)
- [โครงสร้างไฟล์](#โครงสร้างไฟล์)
- [แผนต่อไป](#แผนต่อไป)
- [ข้อควรระวัง](#ข้อควรระวัง)

---

## เป้าหมาย

| รายการ | รายละเอียด |
|---|---|
| WAN | LAN4 (`eth3` / `DEV.ETH.IF4`) เป็น DHCP client แบบ routed + NAT |
| ไม่ย้ายสาย | ใช้สายอัปลิงก์เดิมที่เสียบอยู่ที่ LAN4 |
| Management | PC บน LAN3 (`eth2`) ต้องเข้า web/telnet/root ได้หลัง reboot |
| Shell | รักษา root shell ให้ใช้งานได้ต่อเนื่อง |
| ข้อจำกัดเดิม | WAN เดิมของเครื่องคือ PON เท่านั้น และ AIS UI ซ่อนหน้า WAN config |

---

## ข้อมูลอุปกรณ์

| รายการ | ค่า |
|---|---|
| รุ่น | ZTE F6107A (AIS) |
| Firmware | `V9.0.10P2N14D` |
| U-Boot | `V9.0.10P10N6` |
| Kernel | `Linux 4.1.25`, `ARMv7 Processor rev 1 (v7l)` |
| หน่วยความจำ | 256 MB |
| IP management | `192.168.1.1/24` (บน `br0`) |
| CPU features | **ไม่มี VFP** → ต้องใช้ binary แบบ **armel** (`e_flags 0x5000200`) |
| Serial / MAC | ถูกปิดบังไว้ในเอกสารสาธารณะนี้ |

> **ข้อมูลละเอียดอ่อนถูก redact** — อย่าใส่ serial, MAC address จริง, หรือรหัสผ่านของอุปกรณ์คุณลง repo สาธารณะ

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

## Mapping พอร์ต

| พอร์ตต่อหน้าเครื่อง | Linux interface | DB view | หมายเหตุ |
|---|---|---|---|
| LAN1 | `eth0` | `DEV.ETH.IF1` | อยู่ใน `br0` |
| LAN2 | `eth1` | `DEV.ETH.IF2` | อยู่ใน `br0` |
| LAN3 | `eth2` | `DEV.ETH.IF3` | อยู่ใน `br0` — **ใช้เป็น management หลัก** |
| LAN4 | `eth3` | `DEV.ETH.IF4` | ถูกตั้งเป็น上行/WAN |
| PON | `pon` | `DEV.OPTICAL.IF1` | WAN เดิม ถูกปลดออกจาก DB แล้ว |

หลัง reboot `br0` มีสมาชิก: `eth0 eth1 eth2 nbif0 wlan0 wlan5` และ **ไม่มี `eth3`** (แยกออกจากบริดจ์สำเร็จ)

---

## สิ่งที่ทำได้แล้ว

1. **root shell ถาวร** — telnet `root` ใช้ได้หลัง reboot ต่อเนื่อง
2. **web login** — `admin` ใช้ได้หลัง reboot
3. **แยก LAN4 ออกจากบริดจ์** — `EthPortConfProduct 3 UpStream 1`; `eth0` กลับเข้าบริดจ์ปกติ
4. **DB WAN ถูก persist** — แต่ยังไม่ถูก firmware นำมาใช้สร้าง interface/jffs
5. **DHCP client ภายนอกทำงานได้** — BusyBox `udhcpc` (armel) ขอ lease จาก upstream ได้
6. **NAT + forwarding + policy routing ทำงานได้** — PC บน LAN3 ping `8.8.8.8` ผ่าน `192.168.1.1` สำเร็จ
7. **ยืนยันแล้วว่าการย้ายพอร์ตไม่ช่วย** — เครื่องไม่มี WAN RJ45 แยก; PON คือ WAN เดิมเพียงทางเดียว → ยังใช้ LAN4 ต่อไป

### ผลลัพธ์เมื่อรันสคริปต์แล้ว

| รายการ | ค่าที่ได้ |
|---|---|
| IP บน `eth3` | `<LEASE_IP>/24` (ตัวอย่าง: `192.0.2.72`) |
| Default route | `via <UPSTREAM_GW> dev eth3` |
| DNS | `<UPSTREAM_GW>` |
| Lease time | `43200` วินาที |
| NAT | `MASQUERADE out eth3` |
| Forward | `br0 ↔ eth3` |
| ip_forward | `1` |
| rp_filter | `br0 = 0` |

---

## สิ่งที่ยังติดอยู่

| ปัญหา | หลักฐาน / รายละเอียด |
|---|---|
| **ไม่มี DHCP client ใน firmware** | `ls /bin /sbin /usr/bin \| grep -i dhcp` → ไม่มีเลย; cspd อ้างอิง `/bin/dhcpc` แต่ไฟล์ไม่มีอยู่จริง |
| **firmware ไม่ bring up `eth3`** | `WANCD 0 Status=0`, `RealIFName=""`, `DHCP4CInfo CLIENT3 DHCPStatus=0`, counters เป็น 0 |
| **rootfs อ่านอย่างเดียว** | `/dev/root on / type jffs2 (ro,relatime)`; `mount -o remount,rw` คืนค่า 0 แต่ mountinfo ยังเป็น `ro` |
| **ไม่มี boot hook ใน `/userconfig`** | ไม่มี reference ไปยังสคริปต์ใน `/userconfig` ใน `/etc/rcS.d`, `/etc/init.d`, `/bin/*`, `/sbin/*`, `/usr/bin/*` |
| **`/var/tmp` เป็น tmpfs** | route/iptables/ไฟล์ชั่วคราวหายหลัง reboot เสมอ |
| **CMDPARAMINFO ไม่ใช่ boot hook** | เพิ่ม row แล้ว reboot → ไม่มี marker ถูกสร้าง |
| **static IP ใน DB ไม่ถูก apply** | `IPv4Address 1` มี IP แล้ว แต่ `Status=0`, ไม่มี IP/default route บน `eth3` หลัง reboot |
| **hard-float ใช้ไม่ได้** | BusyBox แบบ `e_flags 0x5000400` ขึ้น `Illegal instruction` → ต้องใช้ armel |

### สิ่งที่ลองแล้วแต่ยังไม่สำเร็จ

- ตั้ง `WAND 0 WANDType 1` (จาก `4` = PON) → reboot แล้ว `eth3` ยังไม่มี IP/route
- ตั้ง `EthLink 2`, `InterfaceStatus 7/16/32` เป็น `WanLanPrority=1` → reboot แล้วค่ากลับไปเป็น `2`
- ตั้ง `WANCD 0 RealIFName=eth3`, `Status=1`, `WANCIP 0 DisconnectReason=0`, `killall cspd` → DHCP counter ยังเป็น 0
- `cmapidbg addtestwandhcp` → ไม่มี output และไม่เปลี่ยน DB
- `ttyredir.cfg`, `homeshield-boot.sh`, `watchdog.sh`, `adblock.sh` → ไม่ใช่ช่องทาง inject shell ตอน boot
- `CMDPARAMINFO` มี `CmdParamPowerOn` ใน binary แต่ row ที่เพิ่มไม่ถูก実行

---

## วิธีใช้งานชั่วคราว

> ทำซ้ำหลัง reboot ทุกครั้งจนกว่าจะพบ boot hook ถาวร

### 1. เตรียมไฟล์บน ONT (ทำครั้งเดียว)

ไฟล์ที่ต้องมีใน `/userconfig`:

| ไฟล์ | ใช้ทำอะไร |
|---|---|
| `busybox_zte` | BusyBox **armel** ที่ใช้รัน `udhcpc` |
| `udhcpc.script` | script ตั้ง IP/route/DNS/NAT ตอนได้ lease |
| `wan_up.sh` | script หลักที่ตั้ง policy route + เริ่ม DHCP + NAT |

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

### 3. ตรวจสอบ

```sh
ifconfig eth3
route -n
ip rule
iptables -t nat -L POSTROUTING -n
cat /var/tmp/wan_status
```

จาก PC ที่อยู่ LAN3 (`192.168.1.50`) ทดสอบ:

```bash
ping 8.8.8.8
```

---

## การตั้งค่า DB ที่ค้างอยู่

ค่าต่อไปนี้ถูก `sendcmd 1 DB save` ไว้แล้ว และอยู่ใน `/userconfig/cfg/db_user_cfg.xml` หลัง reboot:

```text
EthPortConfProduct 0 UpStream=0 AliasName=LAN1
EthPortConfProduct 3 UpStream=1 AliasName=ETH_WAN

EthLink 2 LowerLayers=DEV.ETH.IF4
MultiUplink 0 IF_ID=DEV.ETH.IF4
WAND 0 WANDType=1 EthInterface=DEV.ETH.LINK3 PONOptical=""
WANCD 0 EthInterface=DEV.ETH.LINK3 PONOptical="" Enabled=1
WANCIP 0 EthLink=DEV.ETH.LINK3 IPInterface=DEV.IP.IF5 DHCPClient=DEV.V4DP.CLIENT3
Relation 2 Path=DEV.ETH.IF4.DEV.ETH.LINK3.DEV.IP.IF5.DEV.V4DP.CLIENT3

IPv4Address 1 ViewName=DEV.IP.IF5.V4ADDR1 IPAddress=<LEASE_IP> Gateway=<UPSTREAM_GW>
PRoute 0 DestInterface=DEV.IP.IF5
```

แถวที่เพิ่มเพื่อทดสอบและยังไม่ได้ผล (ควรลบออกถ้าไม่ต้องการ):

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
│   ├── wan_up.sh             # script หลักที่ใช้ได้จริง
│   └── udhcpc.script         # notify script ของ udhcpc
└── tools/
    ├── shf.py                # รันคำสั่ง shell ผ่าน telnet จากไฟล์คำสั่ง
    └── tftp_rrq.py           # TFTP RRQ server สำหรับ push ไฟล์เข้า ONT
```

---

## แผนต่อไป

เรียงตามความน่าจะเป็น:

1. **หา boot hook ที่ writable จริง** — ตรวจ `/Plugin`, `/usr/local/ct`, `/tagparam/paramtag`, `pc_startproc_list`, และ `usrcfgExt` ให้ครบทุก reference
2. **ทำให้ DB ถูก apply จริง** — หา field ที่ firmware ใช้ตัดสินใจสร้าง WAN interface (`WanMode`, `NeedPowerOp`, `WanLanPrority`) แล้วทดสอบ reboot ซ้ำ
3. **แทนที่ `/bin/dhcpc` ด้วย bind mount ตอน boot** — ถ้าหา hook ได้ จะเลิกพึ่งสคริปต์ภายนอกได้
4. **แก้ rootfs ให้ rw** — ยังติดตรง `mount -o remount,rw` ที่คืนค่า 0 แต่ไม่เปลี่ยน mount flag
5. **ยอมรับรัน `/userconfig/wan_up.sh` ด้วยมือหลัง reboot** — เป็นทางเลือกสุดท้ายที่ใช้งานได้แล้ว

---

## ข้อควรระวัง

- อย่า flash firmware หรือเขียน `/dev/mtd*` โดยไม่มี backup และไม่มี serial console
- `sendcmd 1 DB set ...` พิมพ์ตารางทั้งตารางทุกครั้ง ผลลัพธ์มีขนาดใหญ่ ควร redirect ไปไฟล์
- การ `killall cspd` อาจทำให้ web/telnet หายชั่วคราว จนกว่า `pc` จะ restart process
- repo นี้เป็นเอกสารวิจัย **ไม่ใช่ firmware ที่พร้อม install** — ใช้ด้วยความเสี่ยงของคุณเอง
- อย่า commit รหัสผ่านจริง / serial / MAC address ลง public repo
