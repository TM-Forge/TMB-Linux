'use strict';
// Applied only to TMB's dedicated Chromium checkout. Keep file portals intact.
const fs = require('node:fs');
const path = require('node:path');
const root = process.argv[2];
if (!root) throw Error('usage: disable_desktop_handoffs_tmb.cjs CHROMIUM_SRC');
const pending = new Map();
function gate(file, anchor, id, code) {
  let text = pending.get(file) ?? fs.readFileSync(path.join(root, file), 'utf8');
  const marker = `// TMB desktop isolation: ${id}.`;
  // Explicit constant policy block: Clang recognizes intentional disabling,
  // without treating the retained upstream implementation as accidental dead code.
  const policy = '  if ((true)) {  // Intentional TMB build policy.\n' + code.split('\n').map(line => '  ' + line).join('\n') + '\n  }';
  const old = '\n  ' + marker + '\n' + code + '\n';
  if (text.includes(old)) text = text.replace(old, '\n  ' + marker + '\n' + policy + '\n');
  text = text.replace('\n  ' + marker + '\n  if (true) {',
    '\n  ' + marker + '\n  if ((true)) {  // Intentional TMB build policy.');
  if (text.includes(marker)) {
    if (!text.includes('\n  ' + marker + '\n' + policy + '\n')) {
      throw Error('Unexpected existing TMB policy block: ' + file + ' / ' + id);
    }
  } else {
    if (text.split(anchor).length !== 2) throw Error('Expected one hook: ' + file + ' / ' + id);
    text = text.replace(anchor, anchor + '\n  ' + marker + '\n' + policy + '\n');
  }
  pending.set(file, text);
}
function fixDisabledKeyProviderTag(file, tag) {
  let text = pending.get(file) ?? fs.readFileSync(path.join(root, file), 'utf8');
  text = text.replace(
    /(std::move\(callback\)\.Run\(\n)(\s*)std::string\(\), base::unexpected\(KeyError::kTemporarilyUnavailable\)\);/,
    `$1$2"${tag}",\n$2base::unexpected(KeyError::kTemporarilyUnavailable));`);
  pending.set(file, text);
}
const protocol = 'chrome/browser/external_protocol/external_protocol_handler.cc';
// Mailto keeps its local notice; file URLs keep the original handling.
// Put the generic external-app warning in each entrypoint, before Chromium
// looks up a handler or calls platform_util::OpenExternal().
let text = fs.readFileSync(path.join(root, protocol), 'utf8');
const mailMarker = '  // TMB: mail links are notice-only; never dispatch them to the OS.';
if (text.split(mailMarker).length !== 3) throw Error('Apply mailto_notice_tmb.cjs before desktop isolation');
const protocolMarker = '  // TMB desktop isolation: non-file external protocols.';
const protocolGate = `
  if (!url.SchemeIsFile() && !url.SchemeIs("mailto")) {
    if (has_user_gesture) {
      ShowExternalAppUnsupportedMessage(web_contents_getter.Run());
    }
    return;
  }
`;
const noSecurityProtocolGate = `
  if (!url.SchemeIsFile() && !url.SchemeIs("mailto")) {
    ShowExternalAppUnsupportedMessage(web_contents);
    return;
  }
`;
function setProtocolGate(signature, desired) {
  const start = text.indexOf(signature);
  const mail = text.indexOf(mailMarker, start);
  if (start < 0 || mail < 0 || text.split(mailMarker).length !== 3) {
    throw Error('Cannot locate external protocol entrypoint: ' + signature);
  }
  const marker = text.lastIndexOf(protocolMarker, mail);
  if (marker >= start) {
    const bodyStart = marker + protocolMarker.length;
    const body = text.slice(bodyStart, mail);
    const acceptedOld = '\n  if (!url.SchemeIsFile() && !url.SchemeIs("mailto")) {\n    return;\n  }\n\n';
    if (body !== desired && body !== acceptedOld) {
      throw Error('Unexpected existing external-protocol policy block');
    }
    text = text.slice(0, bodyStart) + desired + text.slice(mail);
  } else {
    const insertAt = mail;
    text = text.slice(0, insertAt) + protocolMarker + desired + text.slice(insertAt);
  }
}
setProtocolGate('void ExternalProtocolHandler::LaunchUrl(', protocolGate);
setProtocolGate('void ExternalProtocolHandler::LaunchUrlWithoutSecurityCheck(', noSecurityProtocolGate);

const warningMarker = '// TMB desktop isolation: local unsupported-app notice.';
const warningHelper = `${warningMarker}
void ShowExternalAppUnsupportedMessage(content::WebContents* web_contents) {
  if (!g_accept_requests || !web_contents) {
    return;
  }
  g_accept_requests = false;
  chrome::ShowWarningMessageBoxAsync(
      web_contents->GetTopLevelNativeWindow(), u"TMB",
      u"Opening external apps is not supported in TMB.");
}
`;
if (!text.includes(warningMarker)) {
  const anchor = 'ExternalProtocolHandler::Delegate* g_external_protocol_handler_delegate =\n    nullptr;';
  if (text.split(anchor).length !== 2) throw Error('Cannot locate external-protocol globals');
  text = text.replace(anchor, anchor + '\n\n' + warningHelper.trimEnd());
} else if (!text.includes(warningHelper.trimEnd())) {
  throw Error('Unexpected existing unsupported-app notice helper');
}
pending.set(protocol, text);
gate('chrome/browser/platform_util_linux.cc',
  'void OpenExternal(const GURL& url) {\n  DCHECK_CURRENTLY_ON(BrowserThread::UI);', 'direct-external-url',
  '  if (!url.SchemeIsFile()) return;');
gate('ui/linux/dark_mode_manager_linux.cc',
  '          dbus::ObjectPath(kFreedesktopSettingsObjectPath))) {', 'desktop-theme',
  '  NativeTheme::SetPreferredColorSchemeOverride(\n      NativeTheme::PreferredColorScheme::kDark);\n  return;');
gate('ui/base/idle/idle_linux.cc',
  '  DBusScreenSaverWatcher() : bus_(dbus_thread_linux::GetSharedSessionBus()) {',
  'screensaver-monitor', '    return;');
gate('services/device/wake_lock/power_save_blocker/power_save_blocker_linux.cc',
  '  void Init() {', 'wake-lock-init', '    return;');
gate('services/device/wake_lock/power_save_blocker/power_save_blocker_linux.cc',
  '  void CleanUp() {', 'wake-lock-cleanup', '    return;');
gate('components/system_media_controls/linux/system_media_controls_linux.cc',
  'void SystemMediaControlsLinux::StartService() {', 'mpris-service', '  return;');
// An unstarted media-controls object must still safely accept notifier calls.
// Keep the object (rather than nullptr, which enables a global-key fallback).
for (const [signature, id] of [
  ['SetIsNextEnabled(bool value)', 'next'],
  ['SetIsPreviousEnabled(bool value)', 'previous'],
  ['SetIsPlayPauseEnabled(bool value)', 'play-pause'],
  ['SetIsSeekToEnabled(bool value)', 'seek'],
  ['SetPlaybackStatus(PlaybackStatus value)', 'playback'],
  ['SetThumbnail(const SkBitmap& bitmap)', 'thumbnail'],
  ['UpdateMetadata()', 'metadata'],
  ['UpdatePosition(bool emit_signal)', 'position'],
  ['StartPositionUpdateTimer()', 'position-timer'],
]) {
  gate('components/system_media_controls/linux/system_media_controls_linux.cc',
    `void SystemMediaControlsLinux::${signature} {`, 'mpris-safe-' + id,
    '  if (!properties_) return;');
}
gate('chrome/browser/notifications/notification_platform_bridge_linux.cc',
  '  void Init() {', 'desktop-notifications', '    connected_ = false;\n    return;');
gate('services/device/geolocation/location_provider_linux_portal.cc',
  'void LocationProviderLinuxPortal::StartProvider(bool high_accuracy) {', 'location-portal',
  `  last_result_ = mojom::GeopositionResult::NewError(
      mojom::GeopositionError::New(
          mojom::GeopositionErrorCode::kPositionUnavailable,
          "Desktop location integration is disabled in TMB.", ""));
  if (callback_) callback_.Run(this, last_result_.Clone());
  return;`);
gate('services/device/geolocation/wifi_data_provider_linux.cc',
  'WifiDataProviderLinux::CreateWlanApi() {', 'networkmanager-location', '  return nullptr;');
// User explicitly approved disabling this provider after being informed that
// existing data encrypted with its key may become unreadable. Do not erase data
// or force --password-store=basic as a workaround.
fixDisabledKeyProviderTag('components/os_crypt/async/browser/secret_portal_key_provider.cc', 'tmb-secret-portal-disabled');
gate('components/os_crypt/async/browser/secret_portal_key_provider.cc',
  'void SecretPortalKeyProvider::GetKey(KeyCallback callback) {', 'secret-portal',
  `  std::move(callback).Run(
      "tmb-secret-portal-disabled",
      base::unexpected(KeyError::kTemporarilyUnavailable));
  return;`);
// The user separately approved GNOME Keyring/KWallet disablement as well.
fixDisabledKeyProviderTag('components/os_crypt/async/browser/freedesktop_secret_key_provider.cc', 'tmb-desktop-keyrings-disabled');
gate('components/os_crypt/async/browser/freedesktop_secret_key_provider.cc',
  'void FreedesktopSecretKeyProvider::GetKey(KeyCallback callback) {', 'desktop-keyrings',
  `  std::move(callback).Run(
      "tmb-desktop-keyrings-disabled",
      base::unexpected(KeyError::kTemporarilyUnavailable));
  return;`);
gate('ui/base/accelerators/global_accelerator_listener/global_accelerator_listener_linux.cc',
  '      set_preferred_trigger_(ShouldSetPreferredTrigger()) {', 'global-shortcuts',
  '  service_started_ = false;\n  return;');
gate('chrome/browser/ui/views/eye_dropper/eye_dropper_portal.cc',
  'std::unique_ptr<content::EyeDropper> EyeDropperPortal::Create(\n    content::RenderFrameHost* frame,\n    content::EyeDropperListener* listener) {',
  'screenshot-color-picker', '  return nullptr;');
const launcher = 'chrome/browser/web_applications/os_integration/dynamic_launcher_portal.cc';
gate(launcher,
  'void DynamicLauncherPortal::IsAvailable(\n    base::OnceCallback<void(bool)> callback) {',
  'webapp-launcher-availability', '  std::move(callback).Run(false);\n  return;');
gate(launcher,
  '    PrepareInstallCallback callback) {', 'webapp-launcher-prepare',
  '  std::move(callback).Run(std::nullopt);\n  return;');
gate(launcher,
  '                                    InstallCallback callback) {', 'webapp-launcher-install',
  '  std::move(callback).Run(false);\n  return;');
gate(launcher,
  '                                      UninstallCallback callback) {', 'webapp-launcher-uninstall',
  '  std::move(callback).Run(false);\n  return;');
gate('chrome/browser/shell_integration_linux.cc',
  'bool SetDefaultWebClient(const std::string& scheme) {', 'set-default-handler', '  return false;');
gate('chrome/browser/shell_integration_linux.cc',
  'shell_integration::DefaultWebClientState GetIsDefaultWebClient(\n    const std::string& scheme) {',
  'query-default-handler', '  return shell_integration::UNKNOWN_DEFAULT;');
gate('chrome/browser/shell_integration_linux.cc',
  'bool IsFirefoxDefaultBrowser() {', 'query-firefox-handler', '  return false;');
gate('chrome/browser/ui/views/status_icons/status_tray_linux.cc',
  '    const std::u16string& tool_tip) {', 'status-tray', '  return nullptr;');
// Validate every anchor before changing the checkout, and preserve timestamps
// on repeated builds so unchanged patches do not trigger recompilation.
for (const [file, source] of pending) {
  const target = path.join(root, file);
  if (fs.readFileSync(target, 'utf8') !== source) fs.writeFileSync(target, source);
}
console.log('TMB non-file desktop handoffs disabled; file integration retained.');
