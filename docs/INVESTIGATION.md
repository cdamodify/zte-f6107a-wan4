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

ผล: PC `192.168.1.50` ping `8.8.8.8` ผ่าน `192.168.1.1` สำเร็จ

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

### 4.4 CMDPARAMINFO

ตารางมี field: `ViewName, CmdName, CmdInfo, TimeType, Timer, TimeCount, CmdFlag`

```sh
sendcmd 1 DB addr CMDPARAMINFO
sendcmd 1 DB set CMDPARAMINFO 0 ViewName bootmark
sendcmd 1 DB set CMDPARAMINFO 0 CmdName /userconfig/bootmark.sh
sendcmd 1 DB set CMDPARAMINFO 0 TimeType 1
sendcmd 1 DB set CMDPARAMINFO 0 Timer 1
sendcmd 1 DB set CMDPARAMINFO 0 TimeCount 1
sendcmd 1 DB set CMDPARAMINFO 0 CmdFlag 1
sendcmd 1 DB save
reboot
```

binary มี symbol `CmdParamPowerOn` แต่หลัง reboot `/var/tmp/bootmark` **ไม่ถูกสร้าง** → ไม่ใช่ boot hook ที่ใช้งานได้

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
