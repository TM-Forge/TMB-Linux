#!/usr/bin/env node
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(process.argv[2] || '');
if (!process.argv[2]) { console.error('Usage: tmb-remove-dino.cjs CHROMIUM_SRC'); process.exit(2); }
function edit(rel, transform, required = true) {
  const name = path.join(root, rel);
  if (!fs.existsSync(name)) { if (required) throw new Error('Dino removal patch source not found: ' + name); return; }
  const before = fs.readFileSync(name, 'utf8'), after = transform(before, name);
  if (before !== after) fs.writeFileSync(name, after);
}
function subOnce(source, pattern, replacement, file, description, marker) {
  const matches = [...source.matchAll(new RegExp(pattern.source, pattern.flags.includes('g') ? pattern.flags : pattern.flags + 'g'))];
  if (matches.length !== 1) {
    if (marker && (source.includes('TMB removes the offline dinosaur game') || source.includes('TMB removes offline dinosaur gameplay'))) return source;
    throw new Error('Expected ' + description + ' in ' + file + '; found ' + matches.length);
  }
  return source.replace(pattern, replacement);
}
function replaceLiteral(source, oldText, newText, file, description, required = true) {
  const count = source.split(oldText).length - 1;
  if (count === 0 && !required) return source;
  if (count !== 1) throw new Error('Expected one ' + description + ' in ' + file + '; found ' + count);
  return source.replace(oldText, newText);
}
function replaceAllRegex(source, pattern, replacement) { return source.replace(pattern, replacement); }

function patchResourcesBuild(s, file) {
  const marker = '# TMB removes offline dinosaur gameplay and its TypeScript modules.';
  if (s.includes(marker)) return s;
  const before = s;
  s = s.replace(/^[ \t]*"dino_game\/[^"\n]+\.ts",[ \t]*\n/gm, '');
  const count = [...before.matchAll(/^[ \t]*"dino_game\/[^"\n]+\.ts",[ \t]*\n/gm)].length;
  if (count < 10) throw new Error('Expected Chromium game TypeScript entries in ' + file + '; found ' + count);
  return replaceLiteral(s, '  "neterror.ts",\n', '  "neterror.ts",\n  ' + marker + '\n', file, 'neterror resource entry');
}
function patchNeterrorTs(s, file) {
  const marker = '// TMB removes offline dinosaur gameplay.';
  if (s.includes(marker)) return s.replace(/^  updateInitialInstruction,\n/gm, '');
  s = s.replace('import {assert} from ', marker + '\nimport {assert} from ');
  s = subOnce(s, /^import \{Runner\} from '\.\/dino_game\/offline\.js';\n/m, '', file, 'gameplay import');
  s = subOnce(s, /^import \{loadTimeData\} from '[^']+\/load_time_data\.js';\n/m, '', file, 'game-only loadTimeData import');
  s = subOnce(s, /^    initializeEasterEggHighScore: \(score: number\) => void;\n/m, '', file, 'game callback declaration');
  s = subOnce(s, /^  updateEasterEggHighScore\(score: number\): void;\n  resetEasterEggHighScore\(\): void;\n  trackEasterEgg\(\): void;\n/m, '', file, 'game controller methods');
  s = s.replace(/^  \/\/ Properties that exist in both error pages and tmb:\/\/dino\.\n|^  \/\/ Properties that exist only when there is an actual error and not when\n|^  \/\/ visiting tmb:\/\/dino directly\.\n|^  dinoGame[A-Za-z0-9]+: string;\n|^  isOfflineError\?: boolean;\n/gm, '');
  s = subOnce(s, /^\/\/ Flag to ensure that the Dino game's global singletons[\s\S]*?^let dinoGameInitialized: boolean = false;\n\n/m, '', file, 'game initialization state');
  s = subOnce(s, /^  updateInitialInstruction\(newData\);\n/m, '', file, 'DNS game-instruction call');
  s = subOnce(s, /^\/\/ Use device capabilities to guess the most appropriate initial instruction\.[\s\S]*?^function onDocumentLoad\(\) \{/m, 'function onDocumentLoad() {', file, 'initial game-instruction function');
  s = subOnce(s, /^  updateInitialInstruction\(data\);\n/m, '', file, 'document-load game-instruction call');
  s = subOnce(s, /\n  if \(!isSubFrame && newData\.iconClass === 'icon-offline'\) \{[\s\S]*?\n  \}(?=\n\})/m, '', file, 'offline game startup block');
  return s.replace(/^  updateInitialInstruction,\n/gm, '');
}
function patchNeterrorHtml(s, file) {
  const marker = '<!-- TMB removes offline dinosaur gameplay assets. -->';
  if (s.includes(marker)) return s;
  return subOnce(s, /^[ \t]*<div id="offline-resources">[\s\S]*?^[ \t]*<\/div>[ \t]*\n?/m, marker + '\n', file, 'offline gameplay image and sound container');
}
function matchingCssBrace(text, open) {
  let depth = 1;
  for (let i = open + 1; i < text.length; i += 1) {
    if (text[i] === '{') depth += 1;
    else if (text[i] === '}' && --depth === 0) return i;
  }
  throw new Error('unbalanced CSS block');
}
function pruneGameCss(text) {
  const game = /(?:^|[^\w-])(?:\.offline\b|\.runner-container\b|\.runner-canvas\b|\.controller\b|\.offline-runner-live-region\b|#offline-resources\b|#offline-instruction\b|\.slow-speed-option\b|\.arcade-mode\b)/;
  function rewrite(input) {
    const out = []; let cursor = 0;
    while (cursor < input.length) {
      const open = input.indexOf('{', cursor);
      if (open < 0) { out.push(input.slice(cursor)); break; }
      const close = matchingCssBrace(input, open), prelude = input.slice(cursor, open), body = input.slice(open + 1, close);
      if (prelude.trimStart().startsWith('@')) {
        const nested = rewrite(body);
        if (nested.trim()) out.push(prelude + '{' + nested + '}');
      } else {
        const selectors = prelude.split(',').map(x => x.trim()), kept = selectors.filter(x => x && !game.test(x));
        if (kept.length === selectors.length) out.push(prelude + '{' + body + '}');
        else if (kept.length) {
          const leading = (prelude.match(/^\s*/) || [''])[0], trailing = (prelude.match(/\s*$/) || [''])[0];
          out.push(leading + kept.join(',\n' + leading) + trailing + '{' + body + '}');
        }
      }
      cursor = close + 1;
    }
    return out.join('');
  }
  return rewrite(text);
}
function patchNeterrorCss(s, file) {
  const marker = '/* TMB removes offline dinosaur gameplay styles. */';
  if (s.includes(marker)) return s;
  try { return pruneGameCss(s).trimEnd() + '\n\n' + marker + '\n'; }
  catch (error) { throw new Error('Cannot safely remove game styles from ' + file + ': ' + error.message); }
}
function removeXmlMessages(s) {
  const names = ['IDS_ERRORPAGE_FUN_DISABLED','IDS_ERRORPAGES_GAME_INSTRUCTIONS','IDS_ERRORPAGE_DINO_GAME_DESCRIPTION','IDS_ERRORPAGE_DINO_ARIA_LABEL','IDS_ERRORPAGE_DINO_GAME_START','IDS_ERRORPAGE_DINO_GAME_OVER','IDS_ERRORPAGE_DINO_HIGH_SCORE','IDS_ERRORPAGE_DINO_JUMP','IDS_ERRORPAGE_DINO_SLOW_SPEED_TOGGLE','IDS_ERRORPAGES_GAME_INSTRUCTIONS_TOUCH','IDS_ERRORPAGES_GAME_INSTRUCTIONS_KEYBOARD','IDS_ERRORPAGES_GAME_INSTRUCTIONS_HYBRID','IDS_ERRORPAGE_DINO_ARIA_LABEL_TOUCH','IDS_ERRORPAGE_DINO_ARIA_LABEL_KEYBOARD','IDS_ERRORPAGE_DINO_ARIA_LABEL_HYBRID'];
  for (const name of names) s = s.replace(new RegExp('^[ \\t]*<message name="' + name + '".*?^[ \\t]*<\\/message>[ \\t]*\\n?', 'gms'), '');
  return s.replace(/^[ \t]*<if expr="[^"]+">[ \t]*\n[ \t]*<\/if>[ \t]*\n?/gm, '');
}
function removeOmniboxGameStrings(s) {
  s = s.replace(/^[ \t]*<!-- Pedal #27: PLAY_CHROME_DINO_GAME -->\n/gm, '');
  s = s.replace(/^[ \t]*<message name="[^"]*PLAY_CHROME_DINO_GAME[^"]*".*?^[ \t]*<\/message>[ \t]*\n?/gms, '');
  return s.replace(/^[ \t]*<!-- Same as IDS_OMNIBOX_PEDAL_PLAY_CHROME_DINO_GAME_HINT.*?-->[ \t]*\n?/gms, '');
}
function patchLocalizedError(s, file) {
  const marker = '// TMB removes offline dinosaur gameplay.';
  if (s.includes(marker)) return s.replace(/^const char kChromeUIScheme\[\] = "tmb";\n/gm, '');
  s = subOnce(s, /^#include "components\/error_page\/common\/alt_game_images\.h"\n/m, '', file, 'alternative game image include');
  s = s.replace('#include "base/command_line.h"\n', '').replace('#include "components/error_page/common/error_page_switches.h"\n', '');
  s = subOnce(s, /^const char kChromeUIDinoHost\[\] = "dino";\n/m, '', file, 'game URL host');
  s = s.replace(/^const char kChromeUIScheme\[\] = "tmb";\n/gm, '');
  s = subOnce(s, /  if \(result\.is_offline_error\) \{[\s\S]*?\n  \}\n\n  webui::SetLoadTimeDataDefaults/m, '  ' + marker + '\n  webui::SetLoadTimeDataDefaults', file, 'offline game load-time data');
  s = subOnce(s, /  bool show_game_instructions = failed_url\.GetHost\(\) == kChromeUIDinoHost &&\n                                failed_url\.GetScheme\(\) == kChromeUIScheme;\n\n/, '', file, 'game URL test');
  s = subOnce(s, /  int msg_id = show_game_instructions \? IDS_ERRORPAGES_GAME_INSTRUCTIONS\n                                      : options\.heading_resource_id;/, '  int msg_id = options.heading_resource_id;', file, 'game-specific error heading');
  s = subOnce(s, /  base::CommandLine\* command_line = base::CommandLine::ForCurrentProcess\(\);\n  \/\/ Check if easter egg should be disabled\.[\s\S]*?\n  \}\n\n/m, '', file, 'game disabled-switch handling');
  s = subOnce(s, /  \/\/ Return early and don't add suggestions or other information when showing\n  \/\/ game instructions\.\n  if \(show_game_instructions\) \{[\s\S]*?\n  \}\n/m, '', file, 'game-only error-page return');
  return s;
}
function patchBrowserNetErrorHelperH(s) {
  const marker = '// TMB removes offline dinosaur high-score support.';
  if (s.includes(marker)) return s;
  s = s.replace('#include "chrome/common/network_easter_egg.mojom.h"\n', '')
    .replace('      public chrome::mojom::NetworkDiagnostics,\n      public chrome::mojom::NetworkEasterEgg {',
             '      public chrome::mojom::NetworkDiagnostics {');
  s = subOnce(s, /  static void BindNetworkEasterEgg\([\s\S]*?\n      content::RenderFrameHost\* rfh\);\n/m, '', 'net_error_tab_helper.h', 'high-score binder declaration');
  s = subOnce(s, /  content::RenderFrameHostReceiverSet<chrome::mojom::NetworkEasterEgg>&\n  network_easter_egg_receivers_for_testing\(\) \{[\s\S]*?\n  \}\n/m, '', 'net_error_tab_helper.h', 'high-score test accessor');
  s = subOnce(s, /  \/\/ chrome::mojom::NetworkEasterEgg:\n  void GetHighScore\(GetHighScoreCallback callback\) override;\n  void UpdateHighScore\(uint32_t high_score\) override;\n  void ResetHighScore\(\) override;\n\n/m, '', 'net_error_tab_helper.h', 'high-score overrides');
  s = subOnce(s, /  content::RenderFrameHostReceiverSet<chrome::mojom::NetworkEasterEgg>\n      network_easter_egg_receivers_;\n/m, '', 'net_error_tab_helper.h', 'high-score receiver field');
  s = subOnce(s, /  \/\/ Preference storing the user's current easter egg game high score\.\n  IntegerPrefMember easter_egg_high_score_;\n\n/m, '', 'net_error_tab_helper.h', 'high-score preference field');
  return s + '\n' + marker + '\n';
}
function patchBrowserNetErrorHelperCc(s) {
  const marker = '// TMB removes offline dinosaur high-score support.';
  if (s.includes(marker)) return s;
  s = subOnce(s, /bool IsValidEasterEggTarget\(content::RenderFrameHost& target_frame\) \{[\s\S]*?\n\}\n\n/m, '', 'net_error_tab_helper.cc', 'high-score target validation');
  s = subOnce(s, /\/\/ static\nvoid NetErrorTabHelper::BindNetworkEasterEgg\([\s\S]*?\n\}\n\n/m, '', 'net_error_tab_helper.cc', 'high-score interface binding');
  s = subOnce(s, /  prefs->RegisterIntegerPref\(prefs::kNetworkEasterEggHighScore, 0,\n                             user_prefs::PrefRegistrySyncable::SYNCABLE_PREF\);\n/m, '', 'net_error_tab_helper.cc', 'high-score pref registration');
  s = subOnce(s, /  easter_egg_high_score_\.Init\(prefs::kNetworkEasterEggHighScore,\n                              profile->GetPrefs\(\)\);\n/m, '', 'net_error_tab_helper.cc', 'high-score pref initialization');
  s = subOnce(s, /void NetErrorTabHelper::GetHighScore\(GetHighScoreCallback callback\) \{[\s\S]*?\n\}\n\nvoid NetErrorTabHelper::UpdateHighScore\(uint32_t high_score\) \{[\s\S]*?\n\}\n\nvoid NetErrorTabHelper::ResetHighScore\(\) \{[\s\S]*?\n\}\n\n/m, '', 'net_error_tab_helper.cc', 'high-score methods');
  return s.replace('      network_easter_egg_receivers_(contents, this),\n', '') + '\n' + marker + '\n';
}
function removeGameInterfaceBinding(s) {
  const marker = '// TMB removes the offline dinosaur high-score interface.';
  if (s.includes(marker)) return s;
  s = subOnce(s, /  associated_registry\.AddInterface<chrome::mojom::NetworkEasterEgg>\(\n      base::BindRepeating\([\s\S]*?\n          &render_frame_host\)\);\n/m, '', 'chrome_content_browser_client_receiver_bindings.cc', 'game high-score Mojo binding');
  return s + '\n' + marker + '\n';
}
function patchNetworkErrorUrlLoader(s) {
  const marker = '// TMB returns ordinary invalid-URL handling for the removed dino route.';
  if (s.includes(marker)) return s;
  const body = [
    'void StartNetworkErrorsURLLoader(',
    '    const network::ResourceRequest& request,',
    '    mojo::PendingRemote<network::mojom::URLLoaderClient> client) {',
    '  int net_error = net::ERR_INVALID_URL;',
    '  ' + marker,
    '  std::string error_code_string = request.url.GetPath().substr(1);',
    '',
    '  int temp_code;',
    '  if (base::StringToInt(error_code_string, &temp_code)) {',
    '    // Check for a valid error code.',
    '    if (URLDataManagerBackend::IsValidNetworkErrorCode(temp_code) &&',
    '        temp_code != net::Error::ERR_IO_PENDING) {',
    '      net_error = temp_code;',
    '    }',
    '  }',
    '',
    '  network::URLLoaderCompletionStatus status;',
    '  status.error_code = net_error;',
    '  mojo::Remote<network::mojom::URLLoaderClient>(std::move(client))',
    '      ->OnComplete(status);',
    '}',
  ].join('\n');
  s = subOnce(s, /void StartNetworkErrorsURLLoader\([\s\S]*?^\}/m, body, 'network_error_url_loader.cc', 'network-error URL loader');
  return s.replace('#include "content/public/common/url_constants.h"\n', '');
}
function patchWebuiLoader(s) {
  const marker = 'TMB keeps the internal network-error URL for user-triggered navigations.';
  if (s.includes(marker)) return s;
  s = subOnce(s, / \|\|\n\s+request\.url\.host\(\) == kChromeUIDinoHost/m, '', 'web_ui_url_loader_factory.cc', 'Dino special URL registration');
  return subOnce(s,
    /    \/\/ This path is entered on user-trigger navigations \(e\.g\. from omnibox or\n    \/\/ links\) to tmb:\/\/network-error or tmb:\/\/dino\. Actual network error\n    \/\/ does not trigger this path\.\n/m,
    '    // TMB keeps the internal network-error URL for user-triggered navigations.\n    // Actual network errors do not trigger this path.\n',
    'web_ui_url_loader_factory.cc', 'complete internal URL loader comment');
}
function removeGameHostRow(s) {
  const marker = '// TMB removes the offline dinosaur URL from internal host lists.';
  if (s.includes(marker)) return s;
  s = subOnce(s, /^[ \t]*content::kChromeUIDinoHost,\n/m, '', 'internal host list', 'Dino host entry');
  return s + '\n' + marker + '\n';
}
function removeOmniboxPedal(s) {
  const marker = '// TMB removes the offline dinosaur omnibox pedal.';
  if (s.includes(marker)) return s;
  s = subOnce(s, /class OmniboxPedalPlayChromeDinoGame : public OmniboxPedal \{[\s\S]*?^\};\n\n\/\/ =============================================================================\n/m,
    marker + '\n\n// =============================================================================\n', 'omnibox_pedal_implementations.cc', 'Dino omnibox pedal class');
  const before = [...s.matchAll(/^[ \t]*add\(new OmniboxPedalPlayChromeDinoGame\(\)\);\n/gm)].length;
  if (before !== 2) throw new Error('Expected two Dino omnibox pedal registrations; found ' + before);
  return s.replace(/^[ \t]*add\(new OmniboxPedalPlayChromeDinoGame\(\)\);\n/gm, '');
}
function patchChromeContentBrowserClient(s) {
  const marker = '// TMB removes offline dinosaur child-process switches.';
  if (s.includes(marker)) return s;
  s = subOnce(s, /  static const char\* const kDinosaurEasterEggSwitches\[\] = \{[\s\S]*?\n  command_line->CopySwitchesFrom\(browser_command_line,\n                                 kDinosaurEasterEggSwitches\);\n/m, marker + '\n', 'chrome_content_browser_client.cc', 'child game switch forwarding');
  s = s.replace('#include "components/error_page/common/error_page_switches.h"\n', '');
  return subOnce(s, /      if \(prefs->HasPrefPath\(prefs::kAllowDinosaurEasterEgg\) &&\n          !prefs->GetBoolean\(prefs::kAllowDinosaurEasterEgg\)\) \{\n        command_line->AppendSwitch\(\n            error_page::switches::kDisableDinosaurEasterEgg\);\n      \}\n\n/m, '', 'chrome_content_browser_client.cc', 'game policy switch forwarding');
}
function patchErrorPageBuild(s) {
  const marker = '# TMB removes the offline dinosaur alternate game images.';
  if (s.includes(marker)) return s;
  let count = [...s.matchAll(/^[ \t]*"alt_game_(?:image_data|images)\.(?:cc|h)",[ \t]*\n/gm)].length;
  if (count !== 4) throw new Error('Expected four alternate game image targets; found ' + count);
  s = s.replace(/^[ \t]*"alt_game_(?:image_data|images)\.(?:cc|h)",[ \t]*\n/gm, '');
  count = [...s.matchAll(/^[ \t]*"error_page_switches\.(?:cc|h)",[ \t]*\n/gm)].length;
  if (count !== 2) throw new Error('Expected two game switch targets; found ' + count);
  s = s.replace(/^[ \t]*"error_page_switches\.(?:cc|h)",[ \t]*\n/gm, '');
  return replaceLiteral(s, '    "localized_error.cc",\n', '    "localized_error.cc",\n    ' + marker + '\n', 'error_page/BUILD.gn', 'localized_error.cc target');
}
function patchNetErrorCoreH(s) {
  const marker = '// TMB removes offline dinosaur renderer support.';
  if (s.includes(marker)) return s;
  s = s.replace('    EASTER_EGG,\n', '');
  s = subOnce(s, /    \/\/ Tell the currently displayed error page about the user's current easter\n    \/\/ egg game high score .*?\n    virtual void RequestEasterEggHighScore\(\) = 0;\n\n/m, '', 'net_error_helper_core.h', 'renderer high-score delegate methods');
  s = subOnce(s, /  \/\/ Notifies \|this\| about the current high score that's saved in the user's\n  \/\/ synced preferences\.\n  void OnEasterEggHighScoreReceived\(int high_score\);\n\n/m, '', 'net_error_helper_core.h', 'renderer high-score callback declaration');
  return s + '\n' + marker + '\n';
}
function patchNetErrorCoreCc(s) {
  const marker = '// TMB removes offline dinosaur renderer support.';
  if (s.includes(marker)) return s;
  s = subOnce(s, /void NetErrorHelperCore::OnEasterEggHighScoreReceived\(int high_score\) \{[\s\S]*?\n\}\n\n/m, '', 'net_error_helper_core.cc', 'renderer high-score callback');
  s = subOnce(s, /    case EASTER_EGG:\n      RecordEvent\(error_page::NETWORK_ERROR_EASTER_EGG_ACTIVATED\);\n      delegate_->RequestEasterEggHighScore\(\);\n      return;\n/m, '', 'net_error_helper_core.cc', 'renderer game button handling');
  return s + '\n' + marker + '\n';
}
function patchPageControllerH(s) {
  const marker = '// TMB removes offline dinosaur page-controller methods.';
  if (s.includes(marker)) return s;
  s = subOnce(s, /    \/\/ Save a new high score for the easer egg game .*?\n    virtual void ResetEasterEggHighScore\(\) = 0;\n\n/m, '', 'net_error_page_controller.h', 'page-controller high-score delegate methods');
  s = subOnce(s, /  \/\/ Track easter egg plays and high scores\.\n  bool TrackEasterEgg\(\);\n  bool UpdateEasterEggHighScore\(int high_score\);\n  bool ResetEasterEggHighScore\(\);\n\n/m, '', 'net_error_page_controller.h', 'page-controller high-score declarations');
  return s + '\n' + marker + '\n';
}
function patchPageControllerCc(s) {
  const marker = '// TMB removes offline dinosaur page-controller methods.';
  if (s.includes(marker)) return s;
  s = subOnce(s, /bool NetErrorPageController::TrackEasterEgg\(\) \{[\s\S]*?\n\}\n\nbool NetErrorPageController::UpdateEasterEggHighScore\(int high_score\) \{[\s\S]*?\n\}\n\nbool NetErrorPageController::ResetEasterEggHighScore\(\) \{[\s\S]*?\n\}\n\n/m, '', 'net_error_page_controller.cc', 'page-controller high-score implementations');
  s = subOnce(s, /      \.SetMethod\("trackEasterEgg", &NetErrorPageController::TrackEasterEgg\)\n      \.SetMethod\("updateEasterEggHighScore",\n                 &NetErrorPageController::UpdateEasterEggHighScore\)\n      \.SetMethod\("resetEasterEggHighScore",\n                 &NetErrorPageController::ResetEasterEggHighScore\)\n/m, '', 'net_error_page_controller.cc', 'page-controller high-score JS bindings');
  return s + '\n' + marker + '\n';
}
function patchRendererNetErrorHelperH(s) {
  const marker = '// TMB removes offline dinosaur high-score renderer bridge.';
  if (s.includes(marker)) return s;
  s = s.replace('#include "chrome/common/network_easter_egg.mojom.h"\n', '');
  s = subOnce(s, /  void UpdateEasterEggHighScore\(int high_score\) override;\n  void ResetEasterEggHighScore\(\) override;\n/m, '', 'net_error_helper.h', 'renderer controller overrides');
  s = subOnce(s, /  chrome::mojom::NetworkEasterEgg\* GetRemoteNetworkEasterEgg\(\);\n/m, '', 'net_error_helper.h', 'renderer game remote declaration');
  s = subOnce(s, /  void InitializeErrorPageEasterEggHighScore\(int high_score\) override;\n  void RequestEasterEggHighScore\(\) override;\n/m, '', 'net_error_helper.h', 'renderer high-score callback overrides');
  s = subOnce(s, /  mojo::AssociatedRemote<chrome::mojom::NetworkEasterEgg>\n      remote_network_easter_egg_;\n/m, '', 'net_error_helper.h', 'renderer high-score remote field');
  return s + '\n' + marker + '\n';
}
function patchRendererNetErrorHelperCc(s) {
  const marker = '// TMB removes offline dinosaur high-score renderer bridge.';
  if (s.includes(marker)) return s;
  s = subOnce(s, /chrome::mojom::NetworkEasterEgg\* NetErrorHelper::GetRemoteNetworkEasterEgg\(\) \{[\s\S]*?\n\}\n\n/m, '', 'net_error_helper.cc', 'renderer game remote implementation');
  s = subOnce(s, /void NetErrorHelper::InitializeErrorPageEasterEggHighScore\(int high_score\) \{[\s\S]*?\n\}\n\nvoid NetErrorHelper::RequestEasterEggHighScore\(\) \{[\s\S]*?\n\}\n\nvoid NetErrorHelper::UpdateEasterEggHighScore\(int high_score\) \{[\s\S]*?\n\}\n\nvoid NetErrorHelper::ResetEasterEggHighScore\(\) \{[\s\S]*?\n\}\n\n/m, '', 'net_error_helper.cc', 'renderer high-score bridge methods');
  return s + '\n' + marker + '\n';
}
function patchIosController(s) {
  const marker = '// TMB removes offline dinosaur high-score callbacks.';
  if (s.includes(marker)) return s;
  s = subOnce(s, /  \/\/ Track easter egg plays and high scores\.\n  trackEasterEgg: function\(\) \{[\s\S]*?\n  \},\n\n  updateEasterEggHighScore: function\(highScore\) \{[\s\S]*?\n  \},\n\n  resetEasterEggHighScore: function\(\) \{[\s\S]*?\n  \},\n/m, '', 'error_page_controller_ios.js', 'iOS high-score methods');
  s = subOnce(s, /\/\/ Create a __gCrWeb binding of initializeEasterEggHighScore[\s\S]*?  initializeEasterEggHighScore\(highscore\);\n\};\n?/m, '', 'error_page_controller_ios.js', 'iOS high-score binding');
  return s + '\n' + marker + '\n';
}
function patchNetErrorMetrics(s) {
  return s.replace('  NETWORK_ERROR_EASTER_EGG_ACTIVATED = 12,  // Easter egg activated.', '  // Obsolete metric value 12; reserved to preserve histogram numbering.')
    .replace('  // The error page was shown because the device is offline (this is the dino\n  // page).', '  // The error page was shown because the device is offline.');
}
function removeTestFunction(s, name, file) {
  const pattern = new RegExp('^[ \\t]*(?:(?:TEST|TEST_F|IN_PROC_BROWSER_TEST_F)\\([^\\n]*\\b' + name + '[^\\n]*\\) \\{).*?^\\}[ \\t]*\\n', 'gms');
  const before = s, after = s.replace(pattern, '');
  if (before === after && s.includes(name)) throw new Error('Could not remove removed-game test ' + name + ' from ' + file);
  return after;
}
function removeNetErrorGameTests(s, file) {
  s = removeTestFunction(s, 'CheckEasterEgg', file).replace(/^[ \t]*\/\/ Check that the easter egg is present and initialised\.\n/gm, '');
  if (s.includes('SetupMockCapabilities')) s = subOnce(s, /  \/\/ Set up JS mocks for navigator\.maxTouchPoints and matchMedia\.[\s\S]*?(?= private:)/m, '', file, 'dino instruction test helpers');
  if (s.includes('InputInstructions_KeyboardOnly')) s = subOnce(s, /\/\/ Test that the dino game instructions are updated based on the available input\n\/\/ devices\.[\s\S]*?(?=\/\/ Test that a DNS error occurring in the main frame does not result in an\n\/\/ additional session history entry\.)/m, '', file, 'dino input-instruction tests');
  if (!s.includes('class ErrorPageOfflineTest : public ErrorPageTest')) return s;
  return subOnce(s, /class ErrorPageOfflineTest : public ErrorPageTest \{[\s\S]*?(?=\/\/ A test fixture that simulates failing requests for an IDN domain name\.)/m, '', file, 'offline-game browser test fixture');
}
function removeHighScoreTests(s, file) {
  s = removeTestFunction(s, 'EasterEggHighScoreOnErrorPage', file);
  s = removeTestFunction(s, 'NoEasterEggHighScoreOnNonErrorPage', file);
  if (!s.includes('network_easter_egg_interface()')) return s;
  s = s.replace('    network_easter_egg_receivers_for_testing().SetCurrentTargetFrameForTesting(\n        render_frame_host);\n', '');
  return subOnce(s, /  chrome::mojom::NetworkEasterEgg\* network_easter_egg_interface\(\) \{[\s\S]*?\n  \}\n/m, '', file, 'high-score test accessor');
}
function removeRendererTestStubs(s, file) {
  if (!s.includes('InitializeErrorPageEasterEggHighScore')) return s;
  return subOnce(s, /  void InitializeErrorPageEasterEggHighScore\(int high_score\) override \{\}\n  void RequestEasterEggHighScore\(\) override \{\}\n\n/m, '', file, 'high-score test stubs');
}
function cleanStaleGameComments(s) {
  s = s.replace(/\/\/ If the user is viewing an offline web app then a default page is shown\n\s*\/\/ rather than the dino\./, '// If the user is viewing an offline web app then a default page is shown.');
  return s.replace('// Provides set up for testing the \'auto fetch on dino\' feature.', '// Provides setup for testing automatic offline-page fetching.');
}
function removeMojomTarget(s) {
  const marker = '# TMB removes the offline dinosaur high-score Mojom interface.';
  if (s.includes(marker)) return s;
  s = subOnce(s, /^[ \t]*"network_easter_egg\.mojom",[ \t]*\n/m, '', 'chrome/common/BUILD.gn', 'high-score Mojom target');
  return s + '\n' + marker + '\n';
}

const patches = [
  ['components/neterror/resources/BUILD.gn', patchResourcesBuild],
  ['components/neterror/resources/neterror.ts', patchNeterrorTs],
  ['components/neterror/resources/neterror.html', patchNeterrorHtml],
  ['components/neterror/resources/neterror.css', patchNeterrorCss],
  ['components/error_page/common/localized_error.cc', patchLocalizedError],
  ['chrome/browser/about_flags.cc', s => s.replace('#include "components/error_page/common/error_page_switches.h"\n', '')],
  ['chrome/browser/chrome_content_browser_client_unittest.cc', s => s.replace('#include "components/error_page/common/error_page_switches.h"\n', '')],
  ['components/error_page_strings.grdp', removeXmlMessages],
  ['components/omnibox/resources/omnibox_pedal_synonyms.grd', removeOmniboxGameStrings],
  ['components/omnibox_pedal_ui_strings.grdp', removeOmniboxGameStrings],
  ['content/browser/webui/network_error_url_loader.cc', patchNetworkErrorUrlLoader],
  ['content/browser/webui/web_ui_url_loader_factory.cc', patchWebuiLoader],
  ['chrome/common/webui_url_constants.cc', removeGameHostRow],
  ['chrome/browser/ui/webui/chrome_urls/chrome_urls_handler.cc', removeGameHostRow],
  ['chrome/browser/ui/omnibox/omnibox_pedal_implementations.cc', removeOmniboxPedal],
  ['chrome/browser/chrome_content_browser_client.cc', patchChromeContentBrowserClient],
  ['chrome/browser/net/net_error_tab_helper.h', patchBrowserNetErrorHelperH],
  ['chrome/browser/net/net_error_tab_helper.cc', patchBrowserNetErrorHelperCc],
  ['chrome/browser/chrome_content_browser_client_receiver_bindings.cc', removeGameInterfaceBinding],
  ['components/error_page/common/BUILD.gn', patchErrorPageBuild],
  ['chrome/renderer/net/net_error_helper_core.h', patchNetErrorCoreH],
  ['chrome/renderer/net/net_error_helper_core.cc', patchNetErrorCoreCc],
  ['chrome/renderer/net/net_error_page_controller.h', patchPageControllerH],
  ['chrome/renderer/net/net_error_page_controller.cc', patchPageControllerCc],
  ['chrome/renderer/net/net_error_helper.h', patchRendererNetErrorHelperH],
  ['chrome/renderer/net/net_error_helper.cc', patchRendererNetErrorHelperCc],
  ['components/neterror/resources/error_page_controller_ios.js', patchIosController],
  ['components/error_page/common/net_error_info.h', patchNetErrorMetrics],
  ['chrome/browser/net/errorpage_browsertest.cc', removeNetErrorGameTests],
  ['chrome/browser/net/net_error_tab_helper_unittest.cc', removeHighScoreTests],
  ['chrome/renderer/net/net_error_helper_core_unittest.cc', removeRendererTestStubs],
  ['chrome/renderer/net/net_error_helper.cc', cleanStaleGameComments],
  ['chrome/renderer/net/net_error_helper_core_unittest.cc', cleanStaleGameComments],
  ['chrome/common/BUILD.gn', removeMojomTarget],
];
for (const [file, transform] of patches) edit(file.includes('/') ? root : root, file, transform, false);

for (const relative of [
  'components/neterror/resources/dino_game',
  'components/neterror/resources/sounds/button-press.mp3',
  'components/neterror/resources/sounds/hit.mp3',
  'components/neterror/resources/sounds/score-reached.mp3',
  'components/neterror/resources/images/default_100_percent/offline/100-offline-sprite.png',
  'components/neterror/resources/images/default_200_percent/offline/200-offline-sprite.png',
  'components/error_page/common/alt_game_image_data.cc',
  'components/error_page/common/alt_game_image_data.h',
  'components/error_page/common/alt_game_images.cc',
  'components/error_page/common/alt_game_images.h',
  'components/error_page/common/alt_game_images',
  'components/error_page/common/error_page_switches.cc',
  'components/error_page/common/error_page_switches.h',
  'chrome/common/network_easter_egg.mojom',
]) {
  const target = path.join(root, relative);
  if (fs.existsSync(target)) fs.rmSync(target, { recursive: true, force: true });
}
console.log('TMB offline dinosaur routes, resources, and high-score flows removed.');
