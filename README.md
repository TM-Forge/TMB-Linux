# TMB-Linux — Time Mini Browser สำหรับ Linux

เบราว์เซอร์ Chromium เต็มรูปแบบสำหรับ Linux พร้อม H.264/VA-API ที่ฝังในแอป

## ภาพรวม

TMB-Linux เป็นเบราว์เซอร์ `//chrome` ของ TMOS Ecosystem สำหรับ Linux เท่านั้น build และปล่อย release จากเครื่องจริง (Fedora) ที่มีตัวเบราว์เซอร์ Widevine CDM เมื่อมี และ runtime ของ FFmpeg + libva + Mesa AMD-only ฝังอยู่ แอปอื่นสามารถดึง release ของ TMB-Linux ไปใช้ runtime สื่อได้โดยไม่ต้อง build ใหม่

## ฟีเจอร์

- เบราว์เซอร์ Chromium แบบมีแท็บพร้อมแบรนด์ TMB และ UI ของ TMB
- เปิด URL จากแอปอื่นและไฟล์ desktop: `tmb URL`, `tmb --open-url URL`, `tmb-open-url URL`, desktop `%U`
- Chromium build ด้วย FFmpeg ภายในตัวเอง: `media_use_ffmpeg = true`, `ffmpeg_branding = "Chrome"`, `proprietary_codecs = true` สำหรับ H.264/AAC
- runtime ที่ฝังอยู่: FFmpeg + libva + Mesa เฉพาะ AMD (radeonsi VA-API/DRI + RADV Vulkan) ตามเวอร์ชันใน `ffmpeg-build.conf` และ `mesa-build.conf` ของ repo build
- มี Widevine CDM และแพตช์ความเป็นส่วนตัว/shields ภายในเครื่อง
- หน้า Settings → Shields database มีปุ่ม Update database ดาวน์โหลด EasyList/EasyPrivacy ล่าสุดมาใช้แบบ runtime (เก็บไว้ในโปรไฟล์ที่ `TmbShields/`)
- UI ภาษาอังกฤษและฟอนต์/asset ของ TMB เก็บไว้ในแอป

## ความต้องการ

- Linux x86_64 (Fedora) สำหรับ build และ Wayland session สำหรับรัน
- release ของ FFmpeg-Build และ Mesa-Build สำหรับ runtime สื่อ
- Node.js 18+ สำหรับสคริปต์แพ็กเกจ
- GPU AMD ที่รองรับ VA-API สำหรับ H.264 แบบฮาร์ดแวร์ และ fallback ด้วย FFmpeg ภายใน Chromium

## วิธีรัน

```bash
./install.sh          # ติดตั้งไปที่ ~/TM-Forge/tmb และแทนที่ของเดิมถ้ามีอยู่แล้ว
~/TM-Forge/tmb/tmb https://example.com
~/TM-Forge/tmb/tmb --open-url https://example.com
~/TM-Forge/tmb/tmb-open-url https://example.com
```

`install.sh` ติดตั้ง desktop entry ไว้ที่ `~/.local/share/applications/tmb.desktop` (พร้อมไอคอนใน `~/.local/share/icons/hicolor/scalable/apps/tmb.svg`) โดยชี้ `Exec` มาที่ตำแหน่งที่ติดตั้งจริง ทำให้ค้นหาเจอในเมนูแอป (Super)

ตัว launcher ตั้งค่า `LD_LIBRARY_PATH`, `LIBVA_DRIVERS_PATH`, `LIBGL_DRIVERS_PATH`, `GBM_BACKENDS_PATH`, `VK_DRIVER_FILES` และ EGL vendor ให้ชี้ไปที่ `runtime/` เพื่อไม่ใช้แพ็กเกจ FFmpeg/libva/Mesa ของระบบ

## asset ของ release

`tmb-linux-<version>.tar.gz` มีโฟลเดอร์ `tmb-<version>/` อยู่ด้านบน ภายในประกอบด้วย:

- `tmb`, `tmb-bin`, `TMB.desktop`, `tmb.svg`, `icudtl.dat`, resources และ locales
- `WidevineCdm/` เมื่อเตรียมไว้
- `runtime/ffmpeg/` — `ffmpeg`, `ffprobe`, `ffplay`, `libav*`, `libsw*`, `libva`, headers/pkg-config และ manifest
- `runtime/mesa/` — `radeonsi` VA-API/DRI, RADV Vulkan, EGL/GBM, drirc และ ICD JSON เฉพาะ AMD
- runtime ทั้งสองส่วนดึงจาก release ของ [FFmpeg-Build](https://github.com/TM-Forge/FFmpeg-Build) และ [Mesa-Build](https://github.com/TM-Forge/Mesa-Build) ตามเวอร์ชันใน `ffmpeg-build.conf` / `mesa-build.conf` ตอน build ในเครื่อง
- `libvulkan.so.1`
- `install.sh` สำหรับติดตั้งไปที่ `~/TM-Forge/tmb`

## การตั้งค่า

ไม่มีการใช้ `tmb.conf` แล้ว — เวอร์ชันอ่านจาก `APP_VERSION` (ล็อกไว้ที่ `1.0.0`) ชื่อ binary ล็อกเป็น `tmb` และค่า identity (app id `tmb`, ขนาดหน้าต่างขั้นต่ำ `320x200`) ล็อกไว้ใน `//tma/BUILD.gn` ส่วน startup URL ไม่มีค่าล็อกไว้ — TMB เปิดแท็บใหม่เป็นค่าเริ่มต้น หรือเปิด URL ที่ส่งมาตอนรัน ตัว launcher รองรับ `TMB_SRC`, `TMB_OUT` และ `TMOS_APP_WORK_ROOT` ระหว่าง build ในเครื่อง

| ตัวแปร | ค่าเริ่มต้น | คำอธิบาย |
|---|---|---|
| `TMB_SRC` | `$HOME/chromium-tmb/src` | ตำแหน่ง checkout Chromium ของ TMB |
| `TMB_OUT` | `$TMB_SRC/out/TMB` | โฟลเดอร์ output ของ GN |
| `TMB_DIST` | `$TMOS_APP_WORK_ROOT/TMB/browser` | โฟลเดอร์ stage ของเบราว์เซอร์ |

## build และ release ในเครื่อง (Fedora)

repo นี้ไม่ใช้ GitHub Actions build แล้ว — build และปล่อย release จากเครื่องจริง (Fedora) โดยตรง

หลัง clone repo นี้มา สามารถรัน:

```bash
./local-build-release.sh
```

สคริปต์จะติดตั้ง dependency ที่ต้องใช้ผ่าน `dnf` (Fedora เท่านั้น) แล้ว build/package แอป (รวม runtime ที่ดึงจาก release ของ FFmpeg-Build/Mesa-Build) จากนั้นจะถาม GitHub token แบบ hidden input (`read -s`) เพื่อสร้าง/อัปเดต release และอัปโหลด asset ขึ้น `TM-Forge/TMB-Linux` ให้อัตโนมัติ (token ไม่ถูกเก็บใน repo)

- asset ที่ได้: `tmb-linux-<version>.tar.gz` พร้อม `.sha256`

## repo ที่เกี่ยวข้อง

- [TMA-Linux](https://github.com/TM-Forge/TMA-Linux)
- [TMA-Windows](https://github.com/TM-Forge/TMA-Windows)
- [TMG-Linux](https://github.com/TM-Forge/TMG-Linux)
- [TML-Linux](https://github.com/TM-Forge/TML-Linux)
- [TMS-Linux](https://github.com/TM-Forge/TMS-Linux)
- [TMSystem](https://github.com/TM-Forge/TMSystem)

## สัญญาอนุญาต

GPL-3.0-or-later ดูรายละเอียดได้ที่ [LICENSE](LICENSE)
