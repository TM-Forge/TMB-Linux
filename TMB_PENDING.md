# งาน TMB ที่รอคำสั่งให้ทำต่อ

บันทึกจากข้อความและภาพวันที่ 2026-10-14 เวลา 23:47–23:48 (Asia/Bangkok)

**สถานะ: แก้ทั้ง 7 จุดและ incremental build/package สำเร็จ วันที่ 2026-10-15**

## รายการที่ต้องทำเมื่อผู้ใช้สั่งให้ทำต่อ

1. เอาทั้งส่วน **Spell check** และ **Google Translate** ตามภาพแรกออกจาก Settings รวมตัวเลือกภาษา ปุ่ม Retry และ Customize spell check และปิดระบบ/การดาวน์โหลดที่เกี่ยวข้องตามข้อกำหนดเดิม
2. แก้ไอคอนข้าง **About TMB** ในเมนู Settings ซึ่งยังไม่แสดง
3. คืนกรอบช่อง address/search ในสถานะปกติที่ไม่ได้โฟกัส ขณะนี้กรอบหาย
4. แก้ hover ของแท็บให้เต็มพื้นที่ ไม่มีช่องหรือ margin ด้านขวา
5. แก้ hover ของไอคอน Find/search ที่ยังเป็นวงกลม ให้เป็นสี่เหลี่ยม (ภาพที่ห้า)
6. ลดความหนา/ขนาดกรอบตอนโฟกัสช่อง address/search และทำมุมให้เหลี่ยมจริง (ภาพที่หก)
7. แก้ไอคอนค้นหาจาก Ctrl+F ที่ไปปรากฏในช่อง address/search ให้อยู่ใน UI Find ที่เหมาะสม ไม่อยู่ภายในช่อง URL (ภาพสุดท้าย)

## ภาพอ้างอิงเรียงตามรายการของผู้ใช้

- /home/timeandtime/Pictures/Screenshots/Screenshot From 2026-10-14 23-47-02.png
- /home/timeandtime/Pictures/Screenshots/Screenshot From 2026-10-14 23-47-08.png
- /home/timeandtime/Pictures/Screenshots/Screenshot From 2026-10-14 23-47-16.png
- /home/timeandtime/Pictures/Screenshots/Screenshot From 2026-10-14 23-47-24.png
- /home/timeandtime/Pictures/Screenshots/Screenshot From 2026-10-14 23-47-39.png
- /home/timeandtime/Pictures/Screenshots/Screenshot From 2026-10-14 23-48-44.png
- /home/timeandtime/Pictures/Screenshots/Screenshot From 2026-10-14 23-48-59.png

## ข้อกำหนดที่ยังต้องรักษา

- ใช้ Settings เดิม แก้/ลบเฉพาะจุด ไม่สร้าง Settings ใหม่
- ธีมมืดส้มและ UI สี่เหลี่ยม ไม่มีคำแนะนำ โปรโมต หรือ tooltip
- ทุกการแก้ Chromium ต้องฝังในสคริปต์ของ ./build.sh browser new ใช้คำสั่ง Linux เช่น grep/sed/awk/cp ไม่ใช้ Python, Perl, patch หรือ git ในการ patch
- ./build.sh browser ทำ incremental build และ package เท่านั้น ไม่ clone/setup ไม่ clean เริ่มใหม่
- build ที่ /home/timeandtime/chromium-tmb/src/out/TMB และ package แอป ./browser/tmb
- เก็บ build log ที่ ./browser-build.log และสำเนา ./build.log

## กลับมาดำเนินการ

- ผู้ใช้สั่ง “ทำต่อ” วันที่ 2026-10-15 เริ่มดำเนินการทั้ง 7 จุดแล้ว

## สถานะก่อนหยุด

- ตัวล่าสุด build และ package สำเร็จ วันที่ 2026-10-14 เวลา 23:38 โดยประมาณ
- สคริปต์ธีม/hover ล่าสุด: scripts/orange_tmb.sh เรียกจาก scripts/finalize_minimal_tmb.sh แล้วผ่าน scripts/minimal_tmb.sh ใน setup
- มีการตรวจไฟล์แพ็กเกจและการรันคำสั่งซ้ำ แต่ยังไม่ได้ตรวจภาพ hover ของตัวล่าสุด ภาพที่ผู้ใช้ส่งครั้งนี้เป็นหลักฐานจุดที่ยังต้องแก้
- Log ล่าสุด: browser-build.log, build.log, browser-orange-inspection.log
- บันทึกเดิมก่อนหยุด; ปัจจุบันแก้ครบ 7 จุดและ build/package สำเร็จแล้ว

## ผลหลังทำต่อ

- การแก้ทั้ง 7 จุดฝังใน `scripts/finish_ui_tmb.sh` เรียกหลัง `orange_tmb.sh` จาก `finalize_minimal_tmb.sh` ในเส้นทาง setup ของ `./build.sh browser new`
- ลบการสร้าง Spell check/Translate/Edit dictionary ในหน้า Languages รวมคำอธิบาย translation target; ปิด dictionary loader/downloader และล็อก pref spell checking เป็น false
- About menu ใช้ SVG ใน template โดยตรง; แท็บใช้ overlap เป็น 0; hover ของ site/page-action เป็นมุมเหลี่ยม
- ช่องที่อยู่มีกรอบบาง 1px ด้วย painter เดิมที่กำหนด radius 0 และปิด FocusRing เดิมที่ทำกรอบหนา/มุมโค้ง
- Find page action ไม่แสดงในช่อง URL; คำสั่ง Ctrl+F และแถบ Find เดิมยังคงอยู่
- Build รวม TypeScript, lint และ C++/LINK ผ่าน แล้ว package ลง `browser/` สำเร็จ
- Log: `browser-build.log` และสำเนา `build.log` (มีข้อผิดพลาด compile ครั้งแรกที่แก้แล้ว; ท้ายไฟล์เป็นผลสำเร็จ)
- ยังไม่ได้ตรวจภาพ hover/UI จริงหลัง build ครั้งนี้ และไม่ได้เพิ่มหรือรันชุดทดสอบ

## คำขอเพิ่มเติมวันที่ 2026-10-15 เวลา 08:17–08:19

- ลบหน้า System (proxy/device/organization), On startup และ Appearance รวมช่องค้นหา Settings จาก UI เดิม
- ลบแถว Connection is secure ใน Site info; ข้อความเตือนการเชื่อมต่อผิดปกติยังแสดงตามสถานะจริง
- แก้ข้อความ Chromium บนหน้า network error เป็น TMB
- ยกเลิกตัวบล็อกที่ครอบทั้งโดเมน Google/Gmail และ dependencies; คงรายการกรองโฆษณา/ติดตามและการปิด telemetry ใน source
- จัด favicon ให้กึ่งกลางแนวตั้งเดียวกับชื่อแท็บ
- ปรับ User-Agent ให้มี Chrome compatibility token + TMB และ engine brand ใน Client Hints เพื่อแก้เว็บ Spotify ตรวจไม่พบ desktop browser
- การแก้อยู่ใน `scripts/refine_browser_tmb.sh` ต่อจาก `finish_ui_tmb.sh` ใน setup; incremental build/package สำเร็จแล้ว
- Build รวม TypeScript/lint, GRIT, C++ และ LINK สำเร็จ; package ใหม่ลง `browser/` แล้ว
- เก็บผลล่าสุดที่ `browser-build.log` และ `build.log`; ยังไม่ได้เปิดตรวจ Google/Spotify หรือภาพ UI หลัง build นี้

## คำขอเพิ่มเติมวันที่ 2026-10-15 เวลา 08:29–08:31

- ลบ Manage other data จาก Clear browsing data และแก้กรอบโฟกัส Cancel ของ WebUI เป็น 1px ด้านในปุ่ม
- ทำสวิตช์ native ให้ทั้ง track และ thumb เป็นสี่เหลี่ยม
- ลบ Learn more จากหน้าติดตั้ง web app และแก้ Cancel/native text-button focus เป็นกรอบบางสี่เหลี่ยม
- ล็อก preferred languages เป็น Thai (`th`) ตามด้วย English (United States) (`en-US`); Accept-Language มี fallback `en` ตามปกติ และเอาหน้า Languages ออกจาก Settings
- สคริปต์ `scripts/dialogs_languages_tmb.sh` ถูกเรียกใน setup หลัง `refine_browser_tmb.sh`; incremental build/package สำเร็จแล้ว
- ผลรอบนี้: TypeScript/lint, C++ และ LINK ผ่าน จัดแพ็กเกจลง `browser/` แล้ว; log อยู่ที่ `browser-build.log` และ `build.log`
- ยังไม่ได้ตรวจภาพ UI จริงหลัง build และไม่ได้เพิ่มหรือรันชุดทดสอบ

## ตรวจซ้ำตามคำขอเวลา 08:40

- ผู้ใช้ชี้แจงว่าต้องการให้พื้นหลังแถบแท็บกับแถวช่องที่อยู่คนละสี ไม่ใช่ทำสีประจำแต่ละแท็บ
- กำหนด tab strip #16171b, toolbar #303238 และช่องที่อยู่ #202126; คงสีส้มของแท็บ active/hover
- ตรวจ package พบการแก้ก่อนหน้าถูกแพ็กอยู่ แต่การตรวจเพียง source/PAK ยังไม่ยืนยัน UI ของหน้าต่างที่ผู้ใช้เปิด
- พบจุดที่ควรแก้เพิ่ม: Settings search เคยอาศัย template binding อย่างเดียว จึงเพิ่มการกำหนด showSearch=false บน toolbar instance ใน ready()
- ลบ template และ menu links ของ Appearance/On startup/System/Languages โดยตรงเพิ่มเติมจาก page visibility
- GNOME ปฏิเสธ ScreenshotWindow และ GetWindows (AccessDenied) จึงยังตรวจภาพ UI จริงไม่ได้; ไม่แก้สิทธิ์ระบบและไม่เปิด debug port
- มีสคริปต์ตรวจ read-only `scripts/inspect_tmb_package.cjs` และผล `browser-ui-audit.log`
- รอบตรวจซ้ำเสร็จแล้ว: build/package ผ่าน และการตรวจ package/source/native object freshness/hash ไม่พบ failure (`browser-ui-audit.log`)
- แก้เพิ่มการตั้งค่า showSearch ของ instance และลบ template/menu จริงของทั้ง 4 หน้า รวมการแยกพื้นหลัง 3 ระดับ
- ยังไม่สรุปว่า UI ในหน้าต่างของผู้ใช้หายครบ เพราะการจับภาพ/อ่านหน้าต่างถูก GNOME ปฏิเสธ

## About, blank New Tab, Shields และ Widevine

- ผู้ใช้เลือกปุ่ม Shields บน toolbar แบบ Brave
- ลบ paragraph `aboutProductLicense` จาก About โดยคงไฟล์ LICENSE/credits ที่แพ็ก
- New Tab ทั้ง primary และ third-party ใช้ HTML ว่าง พื้นหลังสีเดียว #18191c และไม่มี script/content
- แยก domain rules ของ EasyList และ EasyPrivacy; เพิ่มสวิตช์ master/ads/trackers ใน toolbar menu และคำสั่ง Reload
- เก็บ prefs `tmb.shields.adblock`/`tmb.shields.tracking` ต่อ profile และส่งการเปลี่ยนผ่าน Mojo ไปยัง NetworkContext ทุก partition โดยไม่ต้อง restart
- TML/build.sh ที่ระบุไม่มี Widevine; พบ Widevine 4.10.3112.0 ที่ติดตั้งกับ Brave ในเครื่อง และนำมาเตรียมสำหรับ build TMB
- เปิด library CDM, Widevine, server certificate, proprietary codecs, ffmpeg Chrome branding และ bundle CDM; build ใหม่กำลังดำเนินการ
- เครื่องใหม่ไม่มี CDM: สคริปต์เตรียม CDM จะดึงจากแพ็กเกจ Chrome Linux ทางการ โดยไม่ติดตั้ง Chrome; รองรับ override TMB_WIDEVINE_DIR

## 2026-10-15 follow-up: local-only security and blank NTP
- User explicitly chose local protection with Google Safe Browsing remaining disabled.
- Neutral URL information icon uses the existing site controls glyph; dangerous/insecure warning icons remain.
- NewTabURLDetails resolves to the bundled blank page instead of the Bing provider homepage.
- Lock strict HTTPS mode (including incognito), disable balanced fallback and certificate-error bypass; third-party cookie mode remains blocked.
- Remove Third-party cookies and Security navigation rows from Privacy settings.
- Reproducible shell changes: scripts/local_security_tmb.sh, last in finalization chain. Build/package pending.
- Completed: incremental compile/link and package succeeded for this follow-up. Latest browser/tmb-bin and resources.pak staged; build log copied to build.log. Native UI and live DRM playback not exercised.

## 2026-10-15 performance/font follow-up
- Installed Noto families inventoried in noto-font-inventory.txt.
- Memory Saver enabled (medium), freezing enabled, intervention tips/discard rings disabled; remove Performance category/menu.
- Correct preload preference key to net.network_prediction_options=2 (disabled); previous unprefixed key did not control actual preload setting.
- Hide certificate details row, disable Live Caption footer, transparent resting action-icon backgrounds.
- Suggestion hover uses selected palette, including dark URL/dimmed text against orange.
- Lock generic font mappings to installed Noto Sans/Serif/Mono and Thai families; native UI Noto Sans and internal WebUI Noto family stack. Website-specific-font scope clarification pending.
- User clarified: lock UI and browser default fonts only; preserve website-authored fonts.
- Completed: final incremental build/link and packaging succeeded including corrected preload key and CPU tier override locked to automatic (-1). Package size 689M. Native UI rendering not inspected in this session.

## 2026-10-15 internal pages / GNOME follow-up
- Remove version WebUI from the allowlist; chrome-urls/about already blocked and now omitted together with version from builtin URL completion.
- Remove Autofill form data and legacy Hosted app data from clear-data options; remove Site settings navigation row.
- Remove remote-device history menu construction, disable session-sync service wiring for this menu, lock sync.managed=true.
- Shared Settings row/button hover foregrounds now dark against orange; toggle rails dark with distinct orange/white thumb.
- Native window class/name TMB; desktop app ID TMB.desktop; theme icon name tmb. scripts/install_tmb_desktop.sh creates package launcher and installs user launcher/icon.
- Build/package pending. Native GNOME icon grouping not yet visually inspected.
- Completed: incremental native compile/link + shared WebUI build + packaging succeeded; user launcher installed at ~/.local/share/applications/TMB.desktop and SVG icon at ~/.local/share/icons/hicolor/scalable/apps/tmb.svg. DesktopName/class/name all match TMB. Native UI/grouping not visually verified.

## 2026-10-15 History/popup + stronger Shields request
- Remove RecentTabs/History submenu from both native command/action menu filters; keep Ctrl+H page.
- Disable history clusters (By group) and remove omnibox bottom aesthetic padding, alignment/shadow edge insets and rounded result-row corners.
- Earlier uBO Lite integration experiment was discarded after the user requested an independently written engine. No uBO/uBO Lite extension, engine, or scriptlet implementation is bundled. The native engine uses the already documented EasyList/EasyPrivacy filter data and TMB-authored site rules.

## 2026-10-15 native Shields and build/setup separation
- `browser new` alone runs dependency/source setup, reproducible source edits, and Widevine preparation. Ordinary `browser` builds and packages the prepared checkout.
- Attach trusted resource-type metadata in URLLoader rather than relying on optional Fetch Metadata request headers.
- Add native domain-scoped CSS hiding, exceptions, Shields renderer state, and automatic tab reload after toggling.
- Independently authored YouTube adapter handles initial player objects, JSON player API responses, and available skip controls. It runs at Chromium's script-enabled document-start hook; document-element notifications forbid JavaScript.
- Remove the actual omnibox BubbleBorder shadow inset and trailing row inset. Suppress internal URL suggestions for partial ordinary input and retired pages from history results.
- Loopback-only regression fixture uses temporary profiles. Passed all four HTTPS/HTTP × Shields on/off cases: domain/path/type/tracker request filtering, ordinary resource preservation, CSS hiding, and YouTube initial/fetch/XHR player metadata handling. See browser-shields-fixture.log.
- Production `./build.sh browser --jobs 8` completed successfully and staged browser/tmb-bin, matching out/TMB/chrome byte for byte. GN confirms tmb_browser_fixture=false and ozone_platform_headless=false; the normal build log contains no setup/source-patching step. Logs: browser-build.log and build.log.
- Native UI appearance and live YouTube/Spotify advertisements were not exercised by the loopback fixture; server-inserted stream advertisements remain outside the guarantees of this implementation.

## 2026-10-15 frame, suggestion contrast and locked Downloads follow-up
- User reports YouTube ad blocking now works.
- Remove the Linux restored-window painter's contrasting one-pixel outline while retaining the title bar fill and existing resize handling.
- Reapply cached omnibox text styling on every hover/selection transition; explicitly set light normal text, readable dimmed text, orange normal URLs and dark highlighted text.
- Hide Save Video Frame beside PiP initially and on supported-action changes; PiP remains available.
- Lock download target to the current user's ~/Downloads (/home/timeandtime/Downloads here), download.prompt_for_download=false and download_bubble.partial_view_enabled=false. Runtime readers enforce the target and both off values.
- Remove the Downloads settings template/menu and disable its settings route via page visibility. The actual downloads list is retained.
- Reproducible source edits are in scripts/frame_downloads_tmb.sh, called only in the browser-new finalization chain. Current checkout patched explicitly for this repair; normal browser build does not run setup.
- Completed: native compilation, Settings resource generation, production link and packaging succeeded. Updated browser/tmb-bin and resources.pak are staged; browser-build.log is copied to build.log. Native UI appearance has not been manually inspected in the running app for this follow-up.

## 2026-10-15 sticky pointer hover and desktop icon follow-up
- Omnibox hover now follows explicit pointer enter/exit events, including child controls. The helper forwards event types, instead of querying Wayland's potentially stale global cursor coordinates after a surface leave.
- Reset hover on reused result rows and update it from drag locations; existing keyboard/click selection remains separate.
- scripts/hover_events_tmb.sh reproduces the source edits in browser-new finalization only.
- Stage the standalone icon as build/tmb.svg on browser packaging. Also bundle browser/tmb.svg and point the generated browser/TMB.desktop Icon entry to the bundled file.
- Completed: native compilation, production link and packaging succeeded; browser/tmb-bin is updated. build/tmb.svg and browser/tmb.svg are present, and browser/TMB.desktop references the bundled SVG. Logs: browser-build.log and build.log. Runtime mouse interaction has not been manually exercised for this follow-up.

## 2026-10-15 control hover, scrollbars, flags and page directory
- Fix child-exit hover churn: request true parent-row exit notifications, ignore child-only exits, and retain hover for unchanged autocomplete matches. This prevents hiding/recreating the remove-suggestion X under the pointer.
- Restore alpha to native hover color tokens and enforce contrasting prominent-button labels in enabled states. Toggle hover highlights use a zero corner radius.
- Native default scrollbar arrows removed, including Blink layout/hit regions and native theme sizing. Default thumbs use gray/orange on dark tracks; CSS-authored colors are retained. Fluent native and compositor corner radii are zero too.
- Add an independently authored dark/orange, Noto, square-control theme to flags app/experiment styles.
- Settings contains a visible expandable TMB page directory for settings, flags, gpu, downloads, history and newtab, with aliases/resource endpoints in a second disclosure. Retired version/chrome-urls pages remain unavailable.
- Reproducible edits: scripts/controls_scrollbars_tmb.sh in the browser-new finalization chain; theme/directory source assets under assets/tmb/.
- Completed: native controls/scrollbar compilation, flags/Settings CSS and TypeScript build checks, production link and packaging succeeded after CSS formatting repair. Updated browser/tmb-bin and resources are staged; logs are browser-build.log and build.log. Runtime pointer interaction and rendered UI have not been manually exercised for this follow-up.

## 2026-10-15 shared button hover contrast audit
- Audit shared native MdTextButton, menu sub-buttons, toolbar/tab-strip ink drops, tab colors and WebUI button/actionable-row/navigation styles.
- Fix dark Settings row labels on translucent dark hover; match solid orange with dark primary/secondary text, child icon and child button foregrounds.
- Position cr-button content above hover/ripple layers and change the host fill and text together for hover and active states.
- Keep native toolbar overlays translucent and hovered icons light. Keep orange tabs' text dark independently and synchronize the tab fill with the immediate text state to avoid fade transitions with a mismatched pair.
- Fix menu sub-button selected fill, primary-container text and explicit default/tonal button surfaces; preserve caller-supplied colors for branded prominent buttons.
- Color calculations include above-foreground overlays. Audited enabled color pairs pass 4.5:1, minimum 4.72:1; previous Settings row pair was 1.35:1. Details: browser-button-contrast-audit.md.
- Reproducible edits: scripts/button_contrast_tmb.sh runs last in browser-new finalization. Ordinary browser builds retain the existing build-only contract.
- Completed: shared WebUI CSS/TypeScript build checks and native compilation/link passed; final production build/package includes the synchronized tab hover state. browser/tmb-bin and resources are staged; browser-build.log is copied to build.log. Shell syntax and seven-file patch idempotence checks passed. Runtime native pointer interaction has not been manually exercised.
