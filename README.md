# MiniDisplay

แอปเมนูบาร์ macOS ตัวเล็ก สำหรับ **ดับจอ built-in อัตโนมัติเมื่อเสียบจอนอก** (clamshell แบบไม่ต้องปิดฝา) — แนวเดียวกับ BetterDisplay แต่มินิมอล ทำอย่างเดียว

- ดับ/เปิดจอ built-in ผ่าน CoreGraphics/SkyLight (`CGSConfigureDisplayEnabled`)
- ดับอัตโนมัติเมื่อมีจอนอก + สั่งเอง/สลับได้จากเมนูบาร์
- Failsafe: เปิดจอ built-in คืนอัตโนมัติเมื่อไม่มีจอนอก และเปิดคืนเสมอตอนออกจากโปรแกรม
- เปิดทำงานเองตอนล็อกอินได้ (SMAppService)
- เมนูบาร์อย่างเดียว ไม่มีหน้าต่าง (LSUIElement)

## ความต้องการของระบบ

- **Apple Silicon** (M1 ขึ้นไป) — จำเป็น การดับจอ built-in ใช้ได้เฉพาะ Apple Silicon
- macOS 14 (Sonoma) ขึ้นไป — ทดสอบบน macOS 26 (Tahoe), MacBook Air M4
- Swift toolchain (Swift 6+) — ตรวจด้วย `swift --version`
  - **ไม่ต้องมี Xcode** ใช้แค่ command-line toolchain (มากับ Xcode หรือ Command Line Tools)
  - ถ้ายังไม่มี: `xcode-select --install`

## Build

```bash
cd ~/Projects/MiniDisplay
./build.sh
```

สคริปต์จะ:
1. `swift build -c release` — คอมไพล์ binary
2. ประกอบ `MiniDisplay.app` (วาง binary + `Info.plist`)
3. เซ็นแบบ ad-hoc (`codesign --sign -`) — พอสำหรับ private API นี้ ไม่ต้อง notarize

ได้ผลลัพธ์เป็น `MiniDisplay.app` ในโฟลเดอร์โปรเจกต์

## รัน

```bash
open MiniDisplay.app
```

จะมีไอคอนขึ้นที่เมนูบาร์ คลิกเพื่อเปิดเมนู:

| เมนู | ทำอะไร |
|------|--------|
| รายชื่อจอแต่ละตัว (จอในตัว / ชื่อจอนอก) | คลิกเพื่อเปิด/ปิดจอนั้นแยกอิสระ (มีเครื่องหมายถูก = เปิดอยู่) — ปิดได้ทุกจอ ยกเว้นจอสุดท้ายที่เหลือ |
| ดับจอในตัวอัตโนมัติเมื่อเสียบจอนอก | สลับโหมด auto (default: เปิด) |
| เปิดเมื่อล็อกอิน | ตั้งให้เปิดเองตอนล็อกอิน |
| ออกจากโปรแกรม | เปิดจอที่ถูกดับไว้คืนทั้งหมดก่อนออกเสมอ |

**การควบคุมแต่ละจออิสระ:** เปิด/ปิดจอในตัวและจอนอกแยกกันได้ — เปิดทั้งสองจอพร้อมกันก็ได้ ปิดตัวไหนก็ได้ auto จะทำงานเฉพาะตอน**เสียบจอนอกเข้ามาใหม่**เท่านั้น จึงไม่ไปกวนทับตอนคุณสั่งเปิดจอในตัวเอง

ดู log ระหว่าง debug ด้วยการรัน binary ตรงๆ:

```bash
./MiniDisplay.app/Contents/MacOS/MiniDisplay
```

หรือดูผ่าน Console.app / `log stream --predicate 'subsystem == "com.kxmonz.MiniDisplay"'`

## ติดตั้งถาวร (ไม่บังคับ)

```bash
cp -R MiniDisplay.app /Applications/
```

แล้วเปิดจาก /Applications ครั้งแรก หาก Gatekeeper เตือน (เพราะเซ็น ad-hoc):
คลิกขวาที่แอป → Open → Open หรือไปที่ System Settings → Privacy & Security → Open Anyway

## โครงสร้างโปรเจกต์

```
MiniDisplay/
  Package.swift                     SwiftPM (executable, macOS 14+)
  build.sh                          build + ประกอบ .app + ad-hoc sign
  Resources/Info.plist              LSUIElement, bundle id, min OS
  Sources/MiniDisplay/
    main.swift                      bootstrap NSApplication (.accessory)
    AppDelegate.swift               เมนูบาร์ (NSStatusItem) + wiring
    DisplayController.swift         แกน: enable/disable จอ + cache display ID + failsafe
    DisplayWatcher.swift            ฟัง event จอ (CGDisplayRegisterReconfigurationCallback) + debounce
    CGSPrivate.swift                ประกาศ private symbol CGSConfigureDisplayEnabled
    Preferences.swift               UserDefaults (auto-disable on/off)
    LoginItem.swift                 launch-at-login (SMAppService)
```

## มันทำงานยังไง

ดับจอ built-in ด้วย private symbol `CGSConfigureDisplayEnabled` (re-export จาก SkyLight ผ่าน CoreGraphics) ครอบด้วย transaction `CGBeginDisplayConfiguration` → `CGCompleteDisplayConfiguration(.forSession)` — ไม่ต้องปิด SIP, ไม่ต้อง entitlement พิเศษ

`DisplayWatcher` ลงทะเบียน `CGDisplayRegisterReconfigurationCallback` แล้ว debounce ~0.5s เมื่อจอเปลี่ยน จึงประเมินสถานะครั้งเดียว: มีจอนอก + auto เปิด → ดับ built-in; ไม่มีจอนอก → เปิด built-in คืน (failsafe)

## หมายเหตุ / ข้อจำกัดสำคัญ

- **ต้อง cache display ID:** บน Apple Silicon เมื่อดับจอ built-in ไปแล้ว มันจะหลุดออกจาก `CGGetOnlineDisplayList` ทั้งหมด ทำให้ query หา ID ใหม่ไม่เจอและเปิดกลับไม่ได้ `DisplayController` จึง cache ID ของจอ built-in ไว้ตอนที่ยังเห็น แล้วใช้ ID เดิมตอนเปิดกลับ (อ้างอิงปัญหา: displayplacer issue #109)
- **failsafe ตอนถอดสายกะทันหัน:** ถ้าถอดจอนอกออกขณะจอ built-in ถูกดับ อาจมีจังหวะที่จอ built-in ยังไม่กลับมาทันที กลไกเปิดคืนใช้ code path เดียวกับที่ทดสอบแล้วว่าได้ผล แต่ถ้าเจอเคสจอค้างดับ กู้ได้ด้วยการ **ปิด-เปิดฝา** หรือ **sleep/wake** เครื่อง
- **อย่ารันคู่กับ BetterDisplay/เครื่องมือคุมจออื่นพร้อมกัน** สองตัวจะแย่งกันคุมจอ ให้ปิดตัวใดตัวหนึ่ง
