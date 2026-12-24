// Read-only verification requested by the user: packaged UI, native inputs and files.
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const crypto = require('node:crypto');
const root = path.resolve(__dirname, '../build');
const src = process.env.TMB_SRC || '/home/timeandtime/chromium-tmb/src';
const read = p => fs.readFileSync(path.join(src, p), 'utf8');
let failures = 0;
function check(name, passed, detail = '') {
  failures += !passed;
  console.log(`${passed ? 'PASS' : 'FAIL'} ${name}${detail ? ': ' + detail : ''}`);
}
function pack(file) {
  const b = fs.readFileSync(file);
  if (b.readUInt32LE(0) !== 5) throw new Error('Unsupported PAK version');
  const entries = [];
  for (let i = 0; i < b.readUInt16LE(8); i++) {
    const id = b.readUInt16LE(12 + i * 6);
    let raw = b.subarray(b.readUInt32LE(14 + i * 6), b.readUInt32LE(20 + i * 6));
    if (raw[0] === 0x1f && raw[1] === 0x8b) raw = zlib.gunzipSync(raw);
    else if (raw[0] === 0x1e && raw[1] === 0x9b) raw = zlib.brotliDecompressSync(raw.subarray(8));
    entries.push({id, text: raw.toString(b[4] === 2 ? 'utf16le' : 'utf8')});
  }
  return entries;
}
console.log('TMB package verification ' + new Date().toISOString());
const resources = pack(path.join(root, 'browser/resources.pak'));
const all = resources.map(x => x.text).join('\n');
const settings = resources.find(x => x.text.includes('function createPageVisibility()'));
check('Main Settings resource identified', !!settings, String(settings?.id));
const ui = settings?.text || '';
const normalVisibility = ui.match(/function createPageVisibility\(\).*?const pageVisibility/s)?.[0] || '';
for (const section of ['appearance', 'onStartup', 'system', 'languages']) {
  check(section + ': normal-profile visibility false in package', normalVisibility.includes(section + ':false'));
  check(section + ': menu and page templates removed from main package', !ui.includes('id="' + section + '"') && !ui.includes('href="/' + section + '"'));
}
check('Settings search disabled on runtime toolbar in package', ui.includes('this.$.toolbar.showSearch=false'));
check('Delete-data dialog packaged', all.includes('deleteBrowsingDataDialog'));
check('Manage other data row absent from package', !all.includes('id="manageOtherGoogleDataRow"'));
check('WebUI Cancel focus thin and inset in package', /outline:\s*1px solid var\(--cr-focus-outline-color\)/.test(all) && /outline-offset:\s*-1px/.test(all));
const filter = read('net/url_request/tmb_privacy_filter.h');
check('Blanket Google-domain block removed', !filter.includes('IsGoogleEndpoint'));
check('Current compiled rule-table schema is present',
  filter.includes('kAdsBlockRules') && filter.includes('kAdsExceptionsRules') &&
  filter.includes('kTrackingBlockRules') && filter.includes('kTrackingExceptionsRules'));
const prefs = read('chrome/browser/prefs/chrome_command_line_pref_store.cc');
check('English US locked in command-line preference store', prefs.includes('SetValue("intl.selected_languages", base::Value("en-US")') && prefs.includes('SetValue("intl.accept_languages", base::Value("en-US,en")'));
const toggle = read('ui/views/controls/button/toggle_button.cc');
check('Native switch track and thumb square', toggle.includes('const SkScalar radius = 0;') && toggle.includes('canvas->DrawRect(thumb_bounds, thumb_flags);'));
const md = read('ui/views/controls/button/md_text_button.cc');
check('Native Cancel focus thin/inset without outer background outline', md.includes('SetHaloThickness(1.0f)') && md.includes('SetHaloInset(0.0f)') && md.includes('SetOutsetFocusRingDisabled(true)') && md.includes('SetProperty(kDrawFocusRingBackgroundOutline, false)'));
check('Install Learn more button creation removed', !read('chrome/browser/ui/views/web_apps/web_app_install_flow_dialog_delegate.cc').includes('.SetId(kLearnMoreButtonId)'));
check('Secure connection row removed', !read('chrome/browser/ui/views/page_info/page_info_main_view.cc').includes('connection_button_ ='));
check('Tab favicons vertically centered', read('chrome/browser/ui/views/tabs/tab.cc').includes('Center(contents_rect.height(), favicon_bounds.height())'));
check('Desktop UA compatibility restored', read('components/embedder_support/user_agent_utils.cc').includes('base::StrCat({"Chrome/", version, " TMB/", version})'));
for (const name of ['md_text_button', 'toggle_button', 'focus_ring']) {
  const source = 'ui/views/controls/' + (name === 'focus_ring' ? '' : 'button/') + name + '.cc';
  const object = 'out/TMB/obj/ui/views/views/' + name + '.o';
  check(name + ': native object compiled after changed source', fs.statSync(path.join(src,object)).mtimeMs >= fs.statSync(path.join(src,source)).mtimeMs);
}
const colors = read('chrome/browser/ui/color/chrome_color_mixers.cc');
check('Tab-strip surface #16171b', colors.includes('tmb[ui::kColorFrameActive] = {SkColorSetRGB(0x16, 0x17, 0x1B)};'));
check('Selected tabs use the same bright orange as hovered tabs',
  colors.includes('constexpr SkColor orange = SkColorSetRGB(0xFF, 0x78, 0x18);') &&
  colors.includes('constexpr SkColor selected = SkColorSetRGB(0xFF, 0x78, 0x18);') &&
  colors.includes('tmb[kColorTabBackgroundActiveFrameActive] = {selected};') &&
  colors.includes('tmb[kColorTabBackgroundSelectedHoverFrameActive] = {orange};'));
check('Address toolbar surface #303238', colors.includes('constexpr SkColor surface = SkColorSetRGB(0x30, 0x32, 0x38);') && colors.includes('tmb[kColorToolbar] = {surface};'));
check('Address field surface #202126', colors.includes('tmb[kColorLocationBarBackground] = {SkColorSetRGB(0x20, 0x21, 0x26)};'));
for (const [built, staged] of [['chrome','tmb-bin'], ['resources.pak','resources.pak']]) {
  const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
  check(staged + ' matches completed build output', hash(path.join(src,'out/TMB',built)) === hash(path.join(root,'browser',staged)));
}
const locale = pack(path.join(root, 'browser/locales/en-US.pak')).map(x => x.text).join('\n');
check('Error page branded TMB in packaged English locale', locale.includes('This page has been blocked by TMB') && !locale.includes('This page has been blocked by Chromium'));
console.log('Native UI capture unavailable: GNOME denied ScreenshotWindow and GetWindows. No native pixel or running-window verification is claimed.');
console.log('Failures: ' + failures);
process.exitCode = failures ? 1 : 0;
