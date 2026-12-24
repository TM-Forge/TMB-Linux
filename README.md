# TMB-Linux — Time Mini Browser สำหรับ Linux

เบราว์เซอร์ Chromium เต็มรูปแบบสำหรับ Linux พร้อม H.264/VA-API ที่ฝังในแอป

## ภาพรวม

TMB-Linux เป็นเบราว์เซอร์ `//chrome` ของ TMOS Ecosystem สำหรับ Linux เท่านั้น build บน GitHub Actions และปล่อย release ที่มีตัวเบราว์เซอร์ Widevine CDM เมื่อมี และ runtime ของ FFmpeg + libva + Mesa AMD-only ฝังอยู่ แอปอื่นสามารถดึง release ของ TMB-Linux ไปใช้ runtime สื่อได้โดยไม่ต้อง build ใหม่

## ฟีเจอร์

- เบราว์เซอร์ Chromium แบบมีแท็บพร้อมแบรนด์ TMB และ UI ของ TMB
- เปิด URL จากแอปอื่นและไฟล์ desktop: `tmb URL`, `tmb --open-url URL`, `tmb-open-url URL`, desktop `%U`
- Chromium build ด้วย FFmpeg ภายในตัวเอง: `media_use_ffmpeg = true`, `ffmpeg_branding = "Chrome"`, `proprietary_codecs = true` สำหรับ H.264/AAC
- runtime ที่ฝังอยู่: FFmpeg + libva + Mesa เฉพาะ AMD (radeonsi VA-API/DRI + RADV Vulkan) ตามเวอร์ชันใน `ffmpeg-build.conf` และ `mesa-build.conf` ของ repo build
- มี Widevine CDM และแพตช์ความเป็นส่วนตัว/shields ภายในเครื่อง
- UI ภาษาอังกฤษและฟอนต์/asset ของ TMB เก็บไว้ในแอป

## ความต้องการ

- Linux x86_64 ที่มี Wayland session
- GitHub Actions runner `ubuntu-24.04` สำหรับ build
- release ของ FFmpeg-Build และ Mesa-Build สำหรับ runtime สื่อ
- Node.js 18+ สำหรับสคริปต์แพ็กเกจ
- GPU AMD ที่รองรับ VA-API สำหรับ H.264 แบบฮาร์ดแวร์ และ fallback ด้วย FFmpeg ภายใน Chromium

## วิธีรัน

```bash
./install.sh          # ติดตั้งไปที่ ~/TMWorks/tmb และแทนที่ของเดิมถ้ามีอยู่แล้ว
~/TMWorks/tmb/tmb https://example.com
~/TMWorks/tmb/tmb --open-url https://example.com
~/TMWorks/tmb/tmb-open-url https://example.com
```

ตัว launcher ตั้งค่า `LD_LIBRARY_PATH`, `LIBVA_DRIVERS_PATH`, `LIBGL_DRIVERS_PATH`, `GBM_BACKENDS_PATH`, `VK_DRIVER_FILES` และ EGL vendor ให้ชี้ไปที่ `runtime/` เพื่อไม่ใช้แพ็กเกจ FFmpeg/libva/Mesa ของระบบ

## build บน GitHub

build ทั้งหมดทำบน GitHub Actions เท่านั้น

- repository: `https://github.com/TM-Forge/TMB-Linux`
- workflow: `.github/workflows/build-release.yml`
- trigger: `workflow_dispatch` (สั่ง build เองผ่าน GitHub Actions)
- asset ที่ได้: `tmb-linux-<version>.tar.gz` พร้อม `.sha256`

## asset ของ release

`tmb-linux-<version>.tar.gz` มีโฟลเดอร์ `tmb-<version>/` อยู่ด้านบน ภายในประกอบด้วย:

- `tmb`, `tmb-bin`, `TMB.desktop`, `tmb.svg`, `icudtl.dat`, resources และ locales
- `WidevineCdm/` เมื่อเตรียมไว้
- `runtime/ffmpeg/` — `ffmpeg`, `ffprobe`, `ffplay`, `libav*`, `libsw*`, `libva`, headers/pkg-config และ manifest
- `runtime/mesa/` — `radeonsi` VA-API/DRI, RADV Vulkan, EGL/GBM, drirc และ ICD JSON เฉพาะ AMD
- runtime ทั้งสองส่วนดึงจาก release ของ [FFmpeg-Build](https://github.com/TM-Forge/FFmpeg-Build) และ [Mesa-Build](https://github.com/TM-Forge/Mesa-Build) ตามเวอร์ชันใน `ffmpeg-build.conf` / `mesa-build.conf` ตอน build บน GitHub Actions
- `libvulkan.so.1`
- `install.sh` สำหรับติดตั้งไปที่ `~/TMWorks/tmb`

## การตั้งค่า

`tmb.conf` กำหนด identity และค่าเริ่มต้นของเบราว์เซอร์ ตัว launcher รองรับ `TMB_SRC`, `TMB_OUT` และ `TMOS_APP_WORK_ROOT` ระหว่าง build บน GitHub

| ตัวแปร | ค่าเริ่มต้น | คำอธิบาย |
|---|---|---|
| `TMB_SRC` | `$HOME/chromium-tmb/src` | ตำแหน่ง checkout Chromium ของ TMB |
| `TMB_OUT` | `$TMB_SRC/out/TMB` | โฟลเดอร์ output ของ GN |
| `TMB_DIST` | `$TMOS_APP_WORK_ROOT/TMB/browser` | โฟลเดอร์ stage ของเบราว์เซอร์ |

## build ในเครื่อง (Fedora)

 بعد clone repo นี้มา สามารถรัน:

```bash
./local-build-release.sh
```

สคริปต์จะติดตั้ง dependency ที่ต้องใช้ผ่าน `dnf` (Fedora เท่านั้น) แล้ว build แอป จากนั้นจะถาม GitHub token เพื่อสร้าง/อัปเดต release และอัปโหลด asset ขึ้น `TM-Forge` ให้อัตโนมัติ

## repo ที่เกี่ยวข้อง

- [TMA-Linux](https://github.com/TM-Forge/TMA-Linux)
- [TMA-Windows](https://github.com/TM-Forge/TMA-Windows)
- [TMG-Linux](https://github.com/TM-Forge/TMG-Linux)
- [TML-Linux](https://github.com/TM-Forge/TML-Linux)
- [TMS-Linux](https://github.com/TM-Forge/TMS-Linux)
- [TMSystem](https://github.com/TM-Forge/TMSystem)

## สัญญาอนุญาต

GPL-3.0-or-later ดูรายละเอียดได้ที่ [LICENSE](LICENSE)
