#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const path = require('node:path');

function file(root, relative) { return path.join(root, relative); }
function read(root, relative) { return fs.readFileSync(file(root,relative),'utf8'); }
function write(root, relative, value) { fs.writeFileSync(file(root,relative),value); }
function between(text,start,end,replacement) {
  const left=text.indexOf(start);
  if (left<0) return text;
  const right=text.indexOf(end,left+start.length);
  if (right<0) throw new Error(`end anchor is missing: ${end}`);
  return text.slice(0,left)+replacement+text.slice(right);
}
function matchingBrace(source, opening) {
  let depth=0,state='code';
  for(let i=opening;i<source.length;i++) {
    const ch=source[i], next=source[i+1]||'';
    if(state==='code') {
      if(ch==='"') state='string';
      else if(ch==="'") state='char';
      else if(ch==='/'&&next==='/') { state='line'; i++; }
      else if(ch==='/'&&next==='*') { state='block'; i++; }
      else if(ch==='{') depth++;
      else if(ch==='}'&&--depth===0) return i+1;
    } else if(state==='string'||state==='char') {
      if(ch==='\\') i++;
      else if((state==='string'&&ch==='"')||(state==='char'&&ch==="'")) state='code';
    } else if(state==='line'&&ch==='\n') state='code';
    else if(state==='block'&&ch==='*'&&next==='/') { state='code'; i++; }
  }
  throw new Error('unmatched C++ brace');
}
function patchPip(root) {
  const rel='chrome/browser/renderer_context_menu/render_view_context_menu.cc';
  let text=read(root,rel); const start='void RenderViewContextMenu::AppendVideoItems() {';
  const end='void RenderViewContextMenu::AppendMediaItems() {';
  let region=text.slice(text.indexOf(start),text.indexOf(end,text.indexOf(start)));
  if(!region.includes('TMB removes the Video frame submenu')) {
    region=region.replace(start,`${start}\n  // TMB removes the Video frame submenu and its actions.\n  constexpr bool kTmbVideoFrameContextMenuEnabled = false;`);
    const replacements=[
      ['if (base::FeatureList::IsEnabled(media::kContextMenuSaveVideoFrameAs)) {','if (kTmbVideoFrameContextMenuEnabled &&\n      base::FeatureList::IsEnabled(media::kContextMenuSaveVideoFrameAs)) {'],
      ['if (base::FeatureList::IsEnabled(media::kContextMenuCopyVideoFrame)) {','if (kTmbVideoFrameContextMenuEnabled &&\n      base::FeatureList::IsEnabled(media::kContextMenuCopyVideoFrame)) {'],
      ['if (base::FeatureList::IsEnabled(media::kContextMenuSearchForVideoFrame) &&','if (kTmbVideoFrameContextMenuEnabled &&\n      base::FeatureList::IsEnabled(media::kContextMenuSearchForVideoFrame) &&'],
    ];
    for(const [oldValue,newValue] of replacements) {
      if(region.split(oldValue).length-1!==1) throw new Error(`expected one video menu condition: ${oldValue}`);
      region=region.replace(oldValue,newValue);
    }
    text=between(text,start,end,region); write(root,rel,text);
  }
}
function patchHttps(root) {
  const rel='components/omnibox/common/omnibox_features.cc'; let text=read(root,rel);
  const marker='TMB defaults typed schemeless URLs to HTTPS.';
  if(!text.includes(marker)) {
    const old='BASE_FEATURE(kDefaultTypedNavigationsToHttps,\n             "OmniboxDefaultTypedNavigationsToHttps",\n             enable_if(IS_IOS));';
    if(text.split(old).length-1!==1) throw new Error(`https-navigation: expected one feature declaration in ${file(root,rel)}`);
    text=text.replace(old,`// ${marker}\nBASE_FEATURE(kDefaultTypedNavigationsToHttps,\n             "OmniboxDefaultTypedNavigationsToHttps",\n             base::FEATURE_ENABLED_BY_DEFAULT);`);
    write(root,rel,text);
  }

  // The feature above upgrades the navigation, but Chromium still formats a
  // typed bare host as http:// in the omnibox match.  Fix the URL fixer so the
  // address bar itself starts from https:// for every schemeless URL.
  const fixerRel='components/url_formatter/url_fixer.cc';
  const fixerMarker='TMB defaults schemeless address-bar input to HTTPS.';
  let fixer=read(root,fixerRel);
  if(!fixer.includes(fixerMarker)) {
    const old='      // Couldn\'t determine the scheme, so just default to http.\n      parts->scheme.reset();\n      scheme = url::kHttpScheme;';
    if(fixer.split(old).length-1!==1) throw new Error(`https-navigation: expected the default-scheme block in ${file(root,fixerRel)}`);
    fixer=fixer.replace(old,`      // Couldn\'t determine the scheme, so just default to HTTPS.\n      // ${fixerMarker}\n      parts->scheme.reset();\n      scheme = url::kHttpsScheme;`);
    write(root,fixerRel,fixer);
  }
}
function patchIncognito(root) {
  const rel='chrome/browser/ui/webui/new_tab_page_third_party/new_tab_page_third_party_ui.cc';
  let text=read(root,rel);
  if(!text.includes('TMB allows its local blank NTP in incognito.')) {
    const old='bool NewTabPageThirdPartyUIConfig::IsWebUIEnabled(\n    content::BrowserContext* browser_context) {\n  Profile* profile = Profile::FromBrowserContext(browser_context);\n  return !profile->IsOffTheRecord();\n}';
    if(!text.includes(old)) throw new Error(`expected NTP WebUI gate not found in ${file(root,rel)}`);
    text=text.replace(old,'bool NewTabPageThirdPartyUIConfig::IsWebUIEnabled(\n    content::BrowserContext* /*browser_context*/) {\n  // TMB allows its local blank NTP in incognito.\n  return true;\n}');
    write(root,rel,text);
  }
  text=read(root,rel);
  if(!text.includes('TMB marks the off-the-record new-tab page.')) {
    const anchor='      profile, chrome::kChromeUINewTabPageThirdPartyHost);';
    if(!text.includes(anchor)) throw new Error(`expected NTP data source creation not found in ${file(root,rel)}`);
    text=text.replace(anchor,`${anchor}\n  // TMB marks the off-the-record new-tab page.\n  source->AddString("tmbIncognitoClass",\n                    profile->IsOffTheRecord() ? "visible" : "");`);
    write(root,rel,text);
  }
}
function patchInternal(root) {
  const rel='chrome/browser/autocomplete/chrome_autocomplete_provider_client.cc'; let client=read(root,rel);
  const marker='TMB only completes the six documented internal pages.';
  if(!client.includes(marker)) {
    const start=client.indexOf('std::vector<std::u16string> ChromeAutocompleteProviderClient::GetBuiltinURLs() {');
    const ret=client.indexOf('  return builtins;',start);
    if(start<0||ret<0) throw new Error(`builtin URL method changed in ${file(root,rel)}`);
    client=client.slice(0,ret)+`  // ${marker}\n  builtins = {u"settings/", u"flags/", u"gpu/", u"downloads/",\n              u"history/", u"newtab/"};\n`+client.slice(ret);
    const sig='ChromeAutocompleteProviderClient::GetBuiltinsToProvideAsUserTypes() {';
    const method=client.indexOf(sig); const end=client.indexOf('\n}',method)+2; const begin=client.lastIndexOf('std::vector<std::u16string>',method);
    if(method<0||end<2||begin<0) throw new Error('typed internal URL method changed');
    client=client.slice(0,begin)+`std::vector<std::u16string>\nChromeAutocompleteProviderClient::GetBuiltinsToProvideAsUserTypes() {\n  // ${marker}\n  return {u"tmb://settings/", u"tmb://flags/", u"tmb://gpu/",\n          u"tmb://downloads/", u"tmb://history/", u"tmb://newtab/"};\n}`+client.slice(end);
    write(root,rel,client);
  }
  const controllerRel='components/omnibox/browser/autocomplete_controller.cc'; let controller=read(root,controllerRel);
  const controllerMarker='TMB routes internal URLs only to its built-in page provider, never Search';
  if(!controller.includes(controllerMarker)) {
    const start=controller.indexOf('bool AutocompleteController::ShouldRunProvider(');
    const anchor='  if (!provider || input_.IsZeroSuggest()) return false;'; const at=controller.indexOf(anchor,start);
    if(start<0||at<0) throw new Error('ShouldRunProvider anchor changed');
    const guard=`\n  // ${controllerMarker}\n  // or saved-history matches.\n  if (base::StartsWith(input_.text(), u"tmb://",\n                       base::CompareCase::INSENSITIVE_ASCII)) {\n    return provider->type() == AutocompleteProvider::TYPE_BUILTIN;\n  }`;
    controller=controller.slice(0,at+anchor.length)+guard+controller.slice(at+anchor.length); write(root,controllerRel,controller);
  }
  const builtinRel='components/omnibox/browser/builtin_provider.cc'; let builtin=read(root,builtinRel);
  const builtinMarker='TMB suppresses bare-scheme completions and matches only documented pages.';
  if(!builtin.includes(builtinMarker)) {
    const old='    // Include some common builtin URLs as the user types the scheme.\n    for (const std::u16string& url :\n         client_->GetBuiltinsToProvideAsUserTypes()) {\n      AddBuiltinMatch(url, std::u16string(), styles);\n    }';
    const replacement=`    // ${builtinMarker}\n    if (!base::StartsWith(text, embedderAbout,\n                          base::CompareCase::INSENSITIVE_ASCII) ||\n        text.size() <= embedderAbout.size()) {\n      return;\n    }\n    const std::u16string typed_page = text.substr(embedderAbout.size());\n    for (const std::u16string& url :\n         client_->GetBuiltinsToProvideAsUserTypes()) {\n      if (!base::StartsWith(url, embedderAbout,\n                            base::CompareCase::INSENSITIVE_ASCII)) continue;\n      const std::u16string page = url.substr(embedderAbout.size());\n      if (base::StartsWith(page, typed_page,\n                           base::CompareCase::INSENSITIVE_ASCII)) {\n        AddBuiltinMatch(url, std::u16string(), styles);\n      }\n    }`;
    if(!builtin.includes(old)) throw new Error(`expected completion loop not found in ${file(root,builtinRel)}`);
    write(root,builtinRel,builtin.replace(old,replacement));
  }
}
function patchDownloads(root) {
  const downloadsRel='chrome/browser/ui/chrome_pages.cc';
  let downloads=read(root,downloadsRel);
  const routeMarker='TMB opens its local downloads page from the menu.';
  if(!downloads.includes(routeMarker)) {
    const start=downloads.indexOf('void ShowDownloads(BrowserWindowInterface* browser) {');
    const end=downloads.indexOf('\n}\n',start);
    if(start<0||end<0) throw new Error(`ShowDownloads implementation missing in ${file(root,downloadsRel)}`);
    const method=downloads.slice(start,end+2);
    const old='ShowSingletonTabOverwritingNTP(browser, GURL(kChromeUIDownloadsURL));';
    if(!method.includes(old)) throw new Error(`ShowDownloads target URL changed in ${file(root,downloadsRel)}`);
    const next=method.replace(old,`// ${routeMarker}\n  ShowSingletonTabOverwritingNTP(browser, GURL("tmb://downloads/"));`);
    write(root,downloadsRel,downloads.slice(0,start)+next+downloads.slice(end+2));
  }

  const bubbleRel='chrome/browser/ui/views/download/bubble/download_bubble_primary_view.cc';
  let bubble=read(root,bubbleRel);
  const marker='TMB removes the shared-device downloads notice.';
  if(!bubble.includes(marker)) {
    const signature='void DownloadBubblePrimaryView::MaybeAddOtrInfoRow(\n    BrowserWindowInterface* browser) {';
    const start=bubble.indexOf(signature), body=bubble.indexOf('{',start), end=matchingBrace(bubble,body);
    if(start<0||body<0||end<0) throw new Error(`download privacy notice method changed in ${file(root,bubbleRel)}`);
    const replacement=`void DownloadBubblePrimaryView::MaybeAddOtrInfoRow(\n    BrowserWindowInterface* /*browser*/) {\n  // ${marker}\n}`;
    bubble=bubble.slice(0,start)+replacement+bubble.slice(end);
    write(root,bubbleRel,bubble);
  }
  bubble=read(root,bubbleRel);
  const helper='bool IsOtrInfoRowEnabled(BrowserWindowInterface* browser) {';
  if(bubble.includes(helper)) {
    const start=bubble.indexOf(helper), body=bubble.indexOf('{',start), end=matchingBrace(bubble,body);
    bubble=bubble.slice(0,start)+bubble.slice(end).replace(/^\n/, '');
    write(root,bubbleRel,bubble);
  }
}
function patchScreenCapture(root) {
  const rel='third_party/blink/renderer/modules/mediastream/media_devices.cc';
  let text=read(root,rel);
  const displayMarker='TMB reports screen capture as unsupported.';
  if(!text.includes(displayMarker)) {
    const method='ScriptPromise<MediaStream> MediaDevices::getDisplayMedia(';
    const at=text.indexOf(method);
    const body=text.indexOf('{',at);
    if(at<0||body<0) throw new Error(`getDisplayMedia method missing in ${file(root,rel)}`);
    const end=matchingBrace(text,body);
    const blocked=`ScriptPromise<MediaStream> MediaDevices::getDisplayMedia(
    ScriptState* script_state,
    const DisplayMediaStreamOptions* /*options*/,
    ExceptionState& exception_state) {
  auto* resolver = MakeGarbageCollected<
      ScriptPromiseResolverWithTracker<UserMediaRequestResult, MediaStream>>(
      script_state, "Media.MediaDevices.GetDisplayMedia", base::Seconds(30));
  auto promise = resolver->Promise();
  if (LocalDOMWindow* window = DomWindow()) {
    // ${displayMarker}
    window->alert(script_state, "Screen sharing is not supported in TMB.");
  }
  resolver->RecordAndThrowDOMException(
      exception_state, DOMExceptionCode::kNotAllowedError,
      "Screen sharing is not supported in TMB.",
      UserMediaRequestResult::kNotAllowedError);
  return promise;
}`;
    text=text.slice(0,at)+blocked+text.slice(end);
    write(root,rel,text);
  }
  const allMarker='TMB disables the all-screens capture API.';
  if(!text.includes(allMarker)) {
    const method='ScriptPromise<IDLSequence<MediaStream>> MediaDevices::getAllScreensMedia(';
    const at=text.indexOf(method);
    const body=text.indexOf('{',at);
    if(at<0||body<0) throw new Error(`getAllScreensMedia method missing in ${file(root,rel)}`);
    const end=matchingBrace(text,body);
    const blocked=`ScriptPromise<IDLSequence<MediaStream>> MediaDevices::getAllScreensMedia(
    ScriptState* script_state,
    ExceptionState& exception_state) {
  auto* resolver = MakeGarbageCollected<ScriptPromiseResolverWithTracker<
      UserMediaRequestResult, IDLSequence<MediaStream>>>(
      script_state, "Media.MediaDevices.GetAllScreensMedia", base::Seconds(6));
  auto promise = resolver->Promise();
  if (LocalDOMWindow* window = DomWindow()) {
    // ${allMarker}
    window->alert(script_state, "Screen sharing is not supported in TMB.");
  }
  resolver->RecordAndThrowDOMException(
      exception_state, DOMExceptionCode::kNotAllowedError,
      "Screen sharing is not supported in TMB.",
      UserMediaRequestResult::kNotAllowedError);
  return promise;
}`;
    text=text.slice(0,at)+blocked+text.slice(end);
    write(root,rel,text);
  }
  for (const [signature, marker] of [
    ['bool TransientActivationRequirementSatisfied(LocalDOMWindow* window) {',
      'TMB screen capture is disabled; upstream activation helper is retained for build compatibility.'],
    ['MediaStreamConstraints* ToMediaStreamConstraints(\n    const DisplayMediaStreamOptions* source) {',
      'TMB screen capture is disabled; upstream options converter is retained for build compatibility.'],
  ]) {
    const markerText = `// ${marker}`;
    if (!text.includes(markerText)) {
      const at = text.indexOf(signature);
      if (at < 0) throw new Error(`Screen-capture helper changed in ${file(root,rel)}: ${signature}`);
      text = text.slice(0, at) + `${markerText}\n[[maybe_unused]] ${text.slice(at, at + signature.length)}` + text.slice(at + signature.length);
      write(root, rel, text);
    }
  }
}
function patchPageInfo(root) {
  const rel='chrome/browser/ui/views/page_info/page_info_main_view.cc';
  let text=read(root,rel); const original=text;
  const siteMarker='TMB removes the Site settings button.';
  if(!text.includes(siteMarker)) {
    const anchor='  if (ui_delegate_->ShouldShowSiteSettings(&link_text_id, &tooltip_text_id)) {';
    const at=text.indexOf(anchor);
    const brace=text.indexOf('{',at);
    if(at<0||brace<0) throw new Error(`Site settings button block missing in ${file(root,rel)}`);
    const end=matchingBrace(text,brace);
    text=text.slice(0,at)+`  // ${siteMarker}\n`+text.slice(end+1);
    text=text.replace('  int link_text_id = 0;\n  int tooltip_text_id = 0;\n','');
  }
  const cookieMethod='void PageInfoMainView::SetCookieInfo(';
  const cookieAt=text.indexOf(cookieMethod);
  const cookieBrace=text.indexOf('{',cookieAt);
  if(cookieAt<0||cookieBrace<0) throw new Error(`SetCookieInfo method missing in ${file(root,rel)}`);
  const cookieEnd=matchingBrace(text,cookieBrace);
  const cookieMarker='TMB removes the Cookies and site data row.';
  if(!text.slice(cookieAt,cookieEnd).includes(cookieMarker)) {
    const signature=text.slice(cookieAt,cookieBrace).replace('cookie_info','/*cookie_info*/');
    text=text.slice(0,cookieAt)+`${signature}{\n  // ${cookieMarker}\n}\n`+text.slice(cookieEnd);
  }
  if(text!==original) write(root,rel,text);

  const permRel='chrome/browser/ui/views/page_info/permission_toggle_row_view.cc';
  let perm=read(root,permRel); const originalPerm=perm;
  const pip=/\s*\|\|\s*\(\s*permission_\.type == ContentSettingsType::AUTO_PICTURE_IN_PICTURE &&\s*base::FeatureList::IsEnabled\(\s*media::kAutoPictureInPicturePageInfoDetails\)\s*\)/;
  if(pip.test(perm)) perm=perm.replace(pip,' /* TMB hides the automatic PiP subpage arrow. */');
  else if(!perm.includes('TMB hides the automatic PiP subpage arrow.')) throw new Error(`PiP arrow condition missing in ${file(root,permRel)}`);
  if(perm!==originalPerm) write(root,permRel,perm);
}
function patchSettingsContentRoute(root) {
  const rel='content/public/browser/webui_config_map.cc'; let text=read(root,rel);
  const marker='TMB blocks the Settings content subpage and its descendants.';
  if(!text.includes(marker)) {
    const anchor='    const auto host = url.host();';
    if(!text.includes(anchor)) throw new Error(`internal URL host gate missing in ${file(root,rel)}`);
    text=text.replace(anchor,`${anchor}\n    // ${marker}\n    if (host == "settings" && url.path().compare(0, 8, "/content") == 0) {\n      return nullptr;\n    }`);
    write(root,rel,text);
  }
}
function patchReadAloud(root) {
  const rel='chrome/browser/renderer_context_menu/render_view_context_menu.cc'; let text=read(root,rel);
  const method='void RenderViewContextMenu::AppendReadAnythingItem() {';
  const at=text.indexOf(method);
  if(at>=0) {
    const endFunction=matchingBrace(text,text.indexOf('{',at)); const region=text.slice(at,endFunction);
    if(region.includes('IDC_CONTENT_CONTEXT_LISTEN_TO_THIS_PAGE')) {
      const feature='  if (features::IsReadAnythingImprovedUiEnabled()) {'; const blockAt=text.indexOf(feature,at);
      if(blockAt<0) throw new Error('Listen menu block structure changed');
      const blockEnd=matchingBrace(text,text.indexOf('{',blockAt));
      text=text.slice(0,blockAt)+'  // TMB removes the nonfunctional Listen to this page menu item.\n'+text.slice(blockEnd);
    }
  } else if(text.includes('IDC_CONTENT_CONTEXT_LISTEN_TO_THIS_PAGE')) throw new Error('Listen menu builder anchor is missing');
  const command='void RenderViewContextMenu::ExecListenToThisPage() {'; const commandAt=text.indexOf(command);
  if(commandAt>=0) {
    const opening=text.indexOf('{',commandAt), end=matchingBrace(text,opening), region=text.slice(commandAt,end);
    if(!region.includes('TMB disables Listen to this page.')) text=text.slice(0,opening+1)+'\n  // TMB disables Listen to this page.\n}'+text.slice(end);
  }
  write(root,rel,text);
}
function patchRestore(root) {
  const rel='chrome/browser/prefs/session_startup_pref.cc'; let text=read(root,rel);
  const marker='TMB restores the last browser session by default.'; if(text.includes(marker)) return;
  const start='SessionStartupPref::Type SessionStartupPref::GetDefaultStartupType() {';
  const at=text.indexOf(start), end=text.indexOf('\n}',at)+2;
  if(at<0||end<2) throw new Error(`startup preference method not found in ${file(root,rel)}`);
  let body=text.slice(at,end); const old='  return SessionStartupPref::DEFAULT;';
  if(body.split(old).length-1!==1) throw new Error(`expected one default startup return in ${file(root,rel)}`);
  body=body.replace(old,`  // ${marker}\n  return SessionStartupPref::LAST;`); write(root,rel,text.slice(0,at)+body+text.slice(end));
}
function patchDarkContent(root) {
  const rel='ui/linux/dark_mode_manager_linux.cc'; let text=read(root,rel);
  const old=`  // TMB forwards the portal color scheme to web content.\n  // This keeps prefers-color-scheme (including site-selected favicons) aligned\n  // with the desktop when the browser is built without a native toolkit.\n  if (linux_ui_themes_->empty()) {\n    NativeTheme::SetPreferredColorSchemeOverride(\n        color_scheme == NativeTheme::PreferredColorScheme::kNoPreference\n            ? std::nullopt\n            : std::make_optional(color_scheme));\n  }\n\n`;
  text=text.replace(old,'');
  const marker='TMB locks web content to the dark color scheme';
  if(!text.includes(marker)) {
    const anchor=`      settings_proxy_(bus_->GetObjectProxy(\n          kFreedesktopSettingsService,\n          dbus::ObjectPath(kFreedesktopSettingsObjectPath))) {\n`;
    if(!text.includes(anchor)) throw new Error(`Linux dark-mode manager constructor not found in ${file(root,rel)}`);
    text=text.replace(anchor,`${anchor}  // ${marker}.\n  // Send a fixed choice without reading the desktop color-scheme preference.\n  if (linux_ui_themes_->empty()) {\n    NativeTheme::SetPreferredColorSchemeOverride(\n        NativeTheme::PreferredColorScheme::kDark);\n    return;\n  }\n`);
  }
  write(root,rel,text);
}
function patchRepairHistory(root) {
  const rel='components/omnibox/browser/autocomplete_result.cc'; let text=read(root,rel);
  const marker='TMB removes unavailable internal pages from history suggestions.';
  const block=`    // ${marker}\n    const auto& destination = match.destination_url;\n    const bool supported_tmb_page =\n        destination.SchemeIs("tmb") &&\n        (destination.host() == "settings" || destination.host() == "flags" ||\n         destination.host() == "gpu" || destination.host() == "downloads" ||\n         destination.host() == "history" || destination.host() == "newtab");\n    if ((destination.SchemeIs("tmb") || destination.SchemeIs("chrome")) &&\n        !supported_tmb_page) {\n      continue;\n    }\n`;
  if(!text.includes(marker)) {
    let start=text.indexOf('    // TMB excludes retired internal URLs even from saved history.');
    if(start<0) start=text.indexOf(`    // ${marker}`);
    const anchor='    std::stringstream debug_stream;';
    if(start<0) { const at=text.indexOf(anchor); if(at<0) throw new Error(`history suggestion anchor missing in ${file(root,rel)}`); text=text.slice(0,at)+block+text.slice(at); }
    else { const end=text.indexOf(anchor,start); if(end<0) throw new Error('history suggestion end anchor missing'); text=text.slice(0,start)+block+text.slice(end); }
  }
  write(root,rel,text);
}
function patchTabAudio(root) {
  // Chromium disables click-to-mute in the tab strip by default. The alert
  // indicator still renders, which makes the speaker icon look interactive
  // while its button is disabled. TMB enables the existing native behavior.
  const featureRel='media/base/media_switches.cc'; let featureText=read(root,featureRel);
  const featureMarker='TMB enables click-to-mute from the tab strip.';
  const disabledFeature=`// Enables user control over muting tab audio from the tab strip.\nBASE_FEATURE(kEnableTabMuting, base::FEATURE_DISABLED_BY_DEFAULT);`;
  const enabledFeature=`// Enables user control over muting tab audio from the tab strip.\n// ${featureMarker}\nBASE_FEATURE(kEnableTabMuting, base::FEATURE_ENABLED_BY_DEFAULT);`;
  if(!featureText.includes(featureMarker)) {
    if(featureText.split(disabledFeature).length-1!==1) {
      throw new Error(`tab audio muting feature declaration not found exactly once in ${file(root,featureRel)}`);
    }
    featureText=featureText.replace(disabledFeature,enabledFeature);
    write(root,featureRel,featureText);
  }

  const rel='chrome/browser/ui/views/tabs/tab/alert_indicator_button.cc'; let text=read(root,rel);
  const marker='TMB audio icon is dark on active or hovered tabs.';
  if(text.includes(marker)) { text=text.replaceAll('GetParent()','parent()'); write(root,rel,text); return; }
  const include='#include "chrome/browser/ui/color/chrome_color_id.h"\n';
  const anchor='#include "chrome/browser/ui/browser_element_identifiers.h"\n';
  if(!text.includes(include)) { if(!text.includes(anchor)) throw new Error('alert indicator include anchor not found'); text=text.replace(anchor,anchor+include); }
  const old=`void AlertIndicatorButton::UpdateIconForAlertState(tabs::TabAlert state) {\n  const ui::ColorId color =\n      GetColorProvider()\n          ? tabs::GetAlertIndicatorColor(state, delegate_->IsApparentlyActive(),\n                                         GetWidget()->ShouldPaintAsActive())\n          : gfx::kPlaceholderColor;\n`;
  const replacement=`void AlertIndicatorButton::UpdateIconForAlertState(tabs::TabAlert state) {\n  // ${marker}\n  const bool highlighted = delegate_->IsApparentlyActive() ||\n                           (parent() && parent()->IsMouseHovered());\n  const ui::ColorId color =\n      GetColorProvider()\n          ? (state == tabs::TabAlert::kAudioPlaying && highlighted\n                 ? kColorTabForegroundActiveFrameActive\n                 : tabs::GetAlertIndicatorColor(\n                       state, delegate_->IsApparentlyActive(),\n                       GetWidget()->ShouldPaintAsActive()))\n          : gfx::kPlaceholderColor;\n`;
  if(!text.includes(old)) throw new Error('audio indicator color anchor not found');
  write(root,rel,text.replace(old,replacement));
}
function patchTabClosing(root) {
  const base='chrome/browser/ui/views/tabs/horizontal/';
  const header=base+'horizontal_tab_closing_helper.h', source=base+'horizontal_tab_closing_helper.cc';
  function once(relative,oldValue,newValue,marker) {
    let text=read(root,relative); if(text.includes(marker)) return;
    if(text.split(oldValue).length-1!==1) throw new Error(`expected one insertion point in ${file(root,relative)}`);
    write(root,relative,text.replace(oldValue,newValue));
  }
  once(header,'  base::OneShotTimer touch_resize_timer_;\n','  base::OneShotTimer touch_resize_timer_;\n  // Re-expand tabs shortly after the last mouse-driven close.\n  base::OneShotTimer mouse_resize_timer_;\n','mouse_resize_timer_');
  once(source,'constexpr auto kTouchResizeLayoutTime = base::Seconds(2);\n','constexpr auto kTouchResizeLayoutTime = base::Seconds(2);\nconstexpr auto kMouseResizeLayoutTime = base::Milliseconds(500);\n','kMouseResizeLayoutTime');
  once(source,'  touch_resize_timer_.Stop();\n  if (source == CloseTabSource::kFromTouch) {','  touch_resize_timer_.Stop();\n  mouse_resize_timer_.Stop();\n  if (source == CloseTabSource::kFromTouch) {','  mouse_resize_timer_.Stop();\n  if (source == CloseTabSource::kFromTouch)');
  once(source,'  touch_resize_timer_.Stop();\n  InvalidateLayout();','  touch_resize_timer_.Stop();\n  mouse_resize_timer_.Stop();\n  InvalidateLayout();','  mouse_resize_timer_.Stop();\n  InvalidateLayout();');
  once(source,'  SetOverrideAvailableWidth(new_override);\n}','  SetOverrideAvailableWidth(new_override);\n  if (!touch_resize_timer_.IsRunning()) {\n    mouse_resize_timer_.Start(\n        FROM_HERE, kMouseResizeLayoutTime,\n        base::BindOnce(&HorizontalTabClosingHelper::ExitTabClosingMode,\n                       base::Unretained(this)));\n  }\n}','kMouseResizeLayoutTime,\n        base::BindOnce(&HorizontalTabClosingHelper::ExitTabClosingMode');
}
function patchQr(root) {
  const rel='components/qr_code_generator/bitmap_generator.cc'; let source=read(root,rel);
  const marker='// TMB uses its TMOS product mark in QR codes.';
  const pattern=/(?<indent>^[ \t]*)case CenterImage::kDino:\s*\n[ \t]*DrawDino\(&canvas,\s*bitmap_bounds,\s*kDinoTileSizePixels,\s*2,\s*paint_black,\s*paint_white\);\s*\n[ \t]*break;/m;
  if(!source.includes(marker)) {
    const matches=[...source.matchAll(new RegExp(pattern.source,'gm'))];
    if(matches.length!==1) throw new Error(`expected one QR center-image branch in ${file(root,rel)}; found ${matches.length}`);
    source=source.replace(pattern,(_match, ...args)=>{const groups=args.at(-1);const indent=groups?.indent||'';return `${indent}case CenterImage::kDino:\n${indent}  ${marker}\n${indent}  DrawProductIcon(&canvas, bitmap_bounds, paint_black, paint_white);\n${indent}  break;`;});
    write(root,rel,source);
  }
  let gen=read(root,rel); const genMarker='// TMB removes the unused pixel dinosaur QR renderer.';
  if(!gen.includes(genMarker)) {
    gen=gen.replace('#include "components/qr_code_generator/dino_image.h"\n','');
    let result=gen.replace(/\/\/ Allow each dino tile to render as this many pixels\.\nstatic const int kDinoTileSizePixels = 4;\n\n/,'');
    if(result===gen) throw new Error('pixel-dino QR size constant missing'); gen=result;
    for(const [regex,label] of [[/SkBitmap CreateDinoBitmap\(\) \{[\s\S]*?\n\}\n\n/,'bitmap builder'],[/void DrawDino\(SkCanvas\* canvas,[\s\S]*?\n\}\n\n/,'renderer']]) {
      result=gen.replace(regex,''); if(result===gen) throw new Error(`pixel-dino QR ${label} missing`); gen=result;
    }
    gen=gen.replace(/\/\/ Unlike the dino, the icon is already padded\./g,'// The icon is already padded.')
      .replace('// Assemble the target rect for the dino image data.','// Assemble the target rect for the center image.')
      .replace('// Paint data modules first, then locators and dino.','// Paint data modules first, then locators and the center image.')
      .replace(/\/\/ The QR version \(i\.e\. size\) must be >= 5 because otherwise the dino\n[ \t]*\/\/ painted over the middle covers too much of the code to be decodable\./,'// The QR version (i.e. size) must be >= 5 to leave enough room for the\n  // center image while keeping the code decodable.');
    if(gen.includes('DrawDino(')||gen.includes('dino_image::')) throw new Error('pixel-dino QR references remain after removal');
    gen=gen.replace('#include "components/qr_code_generator/qr_code_generator.h"',`${genMarker}\n#include "components/qr_code_generator/qr_code_generator.h"`);
    write(root,rel,gen);
  }
  const bubbleRel='chrome/browser/ui/views/qrcode_generator/qrcode_generator_bubble.cc';
  if(fs.existsSync(file(root,bubbleRel))) { let bubble=read(root,bubbleRel); if(bubble.includes('CenterImage::kDino')) write(root,bubbleRel,bubble.replaceAll('CenterImage::kDino','CenterImage::kProductLogo')); }
  const buildRel='components/qr_code_generator/BUILD.gn';
  if(fs.existsSync(file(root,buildRel))) {
    let build=read(root,buildRel).replace(/^[ \t]*"dino_image\.h",[ \t]*\n/gm,'');
    if(!build.includes('TMB removes the pixel-dino QR asset.')) build=build.replace('    "bitmap_generator.cc",\n','    "bitmap_generator.cc",\n    # TMB removes the pixel-dino QR asset.\n');
    write(root,buildRel,build);
  }
  const header=file(root,'components/qr_code_generator/dino_image.h'); if(fs.existsSync(header)) fs.unlinkSync(header);
}
function replaceOnce(args) {
  const [name,oldEncoded,newEncoded,label]=args;
  if(!name||oldEncoded===undefined||newEncoded===undefined||!label) throw new Error('replaceOnce expects FILE OLD NEW LABEL');
  const oldValue=oldEncoded.replaceAll('\\n','\n'), newValue=newEncoded.replaceAll('\\n','\n');
  const text=fs.readFileSync(name,'utf8'); if(text.includes(label)) return;
  const count=text.split(oldValue).length-1;
  if(count!==1) throw new Error(`expected one ${label} anchor in ${name}, found ${count}`);
  fs.writeFileSync(name,text.replace(oldValue,newValue));
}

const actions={pip:patchPip,https:patchHttps,incognito:patchIncognito,internal:patchInternal,downloads:patchDownloads,screenCapture:patchScreenCapture,pageInfo:patchPageInfo,settingsContent:patchSettingsContentRoute,readAloud:patchReadAloud,restore:patchRestore,darkContent:patchDarkContent,repairHistory:patchRepairHistory,tabAudio:patchTabAudio,tabClosing:patchTabClosing,qr:patchQr};
if (require.main === module) {
  const [action, rootArg, ...rest] = process.argv.slice(2);
  if (!action || !rootArg) { console.error('Usage: patch-tmb-source.cjs ACTION CHROMIUM_SRC'); process.exit(2); }
  const root=path.resolve(rootArg);
  try {
    if(action==='replaceOnce') { replaceOnce([rootArg,...rest]); process.exit(0); }
    if(!actions[action]) throw new Error(`unsupported patch action: ${action}`);
    actions[action](root);
  } catch(error) { console.error(`${action}: ${error.message}`); process.exitCode=1; }
}
module.exports = {actions, replaceOnce};
