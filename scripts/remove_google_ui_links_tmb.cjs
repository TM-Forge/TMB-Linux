#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(process.argv[2] || '');
if (!process.argv[2]) {
  console.error('Usage: remove_google_ui_links_tmb.cjs CHROMIUM_SRC');
  process.exit(2);
}

function edit(relative, marker, transforms, forbidden = []) {
  const filename = path.join(root, relative);
  if (!fs.existsSync(filename)) throw new Error(`Missing Chromium UI source: ${filename}`);
  let source = fs.readFileSync(filename, 'utf8');
  for (const [pattern, replacement, label] of transforms) {
    const matches = [...source.matchAll(new RegExp(pattern.source, pattern.flags.includes('g') ? pattern.flags : `${pattern.flags}g`))];
    if (matches.length > 1) throw new Error(`${relative}: expected at most one ${label}, found ${matches.length}`);
    if (matches.length === 1) source = source.replace(pattern, replacement);
  }
  if (!source.includes(marker)) {
    const prefix = path.extname(relative) === '.html' ? `<!-- ${marker} -->\n` : `// ${marker}\n`;
    source = `${prefix}${source}`;
  }
  fs.writeFileSync(filename, source);
  source = fs.readFileSync(filename, 'utf8');
  if (!source.includes(marker)) throw new Error(`${relative}: TMB removal marker missing`);
  for (const value of forbidden) {
    if (source.includes(value)) throw new Error(`${relative}: outgoing Google UI link remains: ${value}`);
  }
}

// Use only when a source intentionally contains several copies of the same
// UI link/action. Ordinary edits stay strict so an upstream layout change is
// still visible instead of silently patching an unexpected number of blocks.
function editAll(relative, marker, transforms, forbidden = []) {
  const filename = path.join(root, relative);
  if (!fs.existsSync(filename)) throw new Error(`Missing Chromium UI source: ${filename}`);
  let source = fs.readFileSync(filename, 'utf8');
  for (const [pattern, replacement, label] of transforms) {
    const flags = pattern.flags.includes('g') ? pattern.flags : `${pattern.flags}g`;
    const globalPattern = new RegExp(pattern.source, flags);
    const matches = [...source.matchAll(globalPattern)];
    if (matches.length) source = source.replace(globalPattern, replacement);
  }
  if (!source.includes(marker)) {
    const prefix = path.extname(relative) === '.html' ? `<!-- ${marker} -->\n` : `// ${marker}\n`;
    source = `${prefix}${source}`;
  }
  fs.writeFileSync(filename, source);
  source = fs.readFileSync(filename, 'utf8');
  if (!source.includes(marker)) throw new Error(`${relative}: TMB removal marker missing`);
  for (const value of forbidden) {
    if (source.includes(value)) throw new Error(`${relative}: outgoing Google UI link remains: ${value}`);
  }
}

edit('chrome/browser/resources/settings/a11y_page/a11y_page.html.ts',
    'TMB removes the Chrome Web Store accessibility link.', [[
      /^([ \t]*)<cr-link-row class="hr" label="\$i18n\{moreFeaturesLink\}"[\s\S]*?^\1<\/cr-link-row>\n/m,
      '$1<!-- TMB removes the Chrome Web Store accessibility link. -->\n',
      'accessibility Web Store row',
    ]], ['@click="${this.onMoreFeaturesLinkClick_}"']);

edit('chrome/browser/resources/settings/a11y_page/a11y_page.ts',
    'TMB removes the external accessibility-store action.', [[
      /^  \/\*\* private \*\/\n  protected onMoreFeaturesLinkClick_\(\) \{[\s\S]*?^  }\n/m,
      '  // TMB removes the external accessibility-store action.\n',
      'accessibility Web Store handler',
    ]], ['chrome.google.com/webstore']);

edit('chrome/browser/resources/settings/about_page/about_page.html.ts',
    'TMB removes Google-owned About-page links.', [[
      /^        <a \?hidden="\$\{!this\.shouldShowLearnMoreLink_\(\)\}" target="_blank"\n            href="https:\/\/support\.google\.com\/chrome\?p=update_error"[\s\S]*?        <\/a>\n/m,
      '        <!-- TMB removes Google-owned About-page links. -->\n',
      'update-error Google help link',
    ], [
      /^        <a href="\$i18n\{aboutObsoleteSystemURL\}" target="_blank"[\s\S]*?        <\/a>\n/m,
      '',
      'unsupported-system external help link',
    ], [
      /^<if expr="_google_chrome and is_macosx">[\s\S]*?^<\/if>\n/m,
      '',
      'Google updater promotion section',
    ], [
      /^<if expr="_google_chrome">[\s\S]*?^<\/if>\n/m,
      '',
      'Google-only About actions',
    ]], ['support.google.com', 'aboutObsoleteSystemURL']);

edit('chrome/browser/resources/settings/appearance_page/appearance_page.ts',
    'TMB keeps installed theme details local.', [[
      /^      this\.themeUrl_ = 'https:\/\/chrome\.google\.com\/webstore\/detail\/' \+ themeId;\n/m,
      '      // TMB keeps installed theme details local.\n      this.themeUrl_ = \'\';\n',
      'Chrome Web Store theme URL',
    ]], ['chrome.google.com/webstore']);

edit('chrome/browser/resources/extensions/detail_view.html.ts',
    'TMB removes the Google extension-store link.', [[
      /^    <cr-link-row class="hr" \?hidden="\$\{!this\.data\.webStoreUrl\.length\}"\n        id="viewInStore"[\s\S]*?    <\/cr-link-row>\n/m,
      '    <!-- TMB removes the Google extension-store link. -->\n',
      'extension Web Store row',
    ], [
      /^    <cr-link-row class="hr" \?hidden="\$\{!this\.showOpenReviewPageLink_\(\)\}"\n        id="rateLink"[\s\S]*?    <\/cr-link-row>\n/m,
      '    <!-- TMB removes the Google extension review link. -->\n',
      'extension review link',
    ]], ['id="viewInStore"', 'id="rateLink"']);

edit('chrome/browser/resources/extensions/detail_view.html.ts',
    'TMB removes the extension deprecation help link.', [[
      /^          <div class="section-content"\n              \.innerHTML="\$\{this\.getMv2DeprecationMessageSubtitle_\(\)\}">\n          <\/div>\n/m,
      '          <!-- TMB removes the extension deprecation help link. -->\n',
      'MV2 deprecation help link',
    ]], ['getMv2DeprecationMessageSubtitle_()']);

edit('chrome/browser/resources/extensions/detail_view.ts',
    'TMB removes Google extension-store actions.', [[
      /^    rateLink: CrLinkRowElement,\n/m,
      '',
      'extension review link element typing',
    ], [
      /^  protected onViewInStoreClick_\(\) \{[\s\S]*?^  }\n/m,
      '  // TMB removes Google extension-store actions.\n',
      'extension Web Store action',
    ], [
      /^  protected onOpenReviewPageClick_\(\) \{[\s\S]*?^  }\n/m,
      '',
      'extension review action',
    ], [
      /^  protected getMv2DeprecationMessageSubtitle_\(\): TrustedHTML \{[\s\S]*?^  }\n/m,
      '  // TMB removes the extension deprecation help link.\n',
      'MV2 deprecation help URL builder',
    ]], ['support.google.com/chrome_webstore']);

edit('chrome/browser/resources/extensions/mv2_deprecation_panel.html.ts',
    'TMB removes the MV2 Google help link.', [[
      /^      <div class="cr-secondary-text" \.innerHTML="\$\{this\.getSubtitleString_\(\)\}">\n      <\/div>\n/m,
      '      <!-- TMB removes the MV2 Google help link. -->\n',
      'MV2 panel help link',
    ]], ['getSubtitleString_()']);

edit('chrome/browser/resources/extensions/mv2_deprecation_panel.ts',
    'TMB removes the MV2 Google help URL.', [[
      /^    const subtitleLink = 'https:\/\/support\.google\.com\/chrome_webstore\?' \+\n        'p=unsupported_extensions';\n/m,
      '    // TMB removes the MV2 Google help URL.\n',
      'MV2 panel help URL',
    ], [
      /^    const subtitleVar = 'mv2DeprecationPanelDisabledSubtitle';\n/m,
      '',
      'unused MV2 linked subtitle key',
    ], [
      /^    const subtitle = await PluralStringProxyImpl[\s\S]*?this\.subtitleString_ =\n        this\.subtitleString_\.replace\('\$2', this\.i18n\('opensInNewTab'\)\);\n/m,
      '',
      'MV2 panel linked subtitle construction',
    ]], ['support.google.com/chrome_webstore']);

edit('chrome/browser/resources/extensions/item.html.ts',
    'TMB removes the Google extension review control.', [[
      /^      <div id="rate-link-container"[\s\S]*?      <\/div>\n/m,
      '      <!-- TMB removes the Google extension review control. -->\n',
      'extension list review control',
    ]], ['id="rate-link"']);

edit('chrome/browser/resources/extensions/item.ts',
    'TMB removes Google extension review actions.', [[
      /^  protected onOpenReviewPageClick_\(\) \{[\s\S]*?^  }\n/m,
      '  // TMB removes Google extension review actions.\n',
      'extension list review action',
    ]], ['delegate.openReviewPage(this.data.id)']);

edit('chrome/browser/resources/bookmarks/command_manager.ts',
    'TMB removes the Google bookmarks help command.', [[
      /^          Command\.EXPORT,\n          \/\/ <hr>\n          Command\.HELP_CENTER,\n/m,
      '          Command.EXPORT,\n          // TMB removes the Google bookmarks help command.\n',
      'bookmark toolbar help command',
    ], [
      /^      case Command\.HELP_CENTER:\n        window\.open\('https:\/\/support\.google\.com\/chrome\/\?p=bookmarks'\);\n        break;\n/m,
      '      case Command.HELP_CENTER:\n        break;\n',
      'bookmark Google help action',
    ]], ['support.google.com/chrome/?p=bookmarks']);

for (const relative of [
  'chrome/browser/resources/settings/autofill_page/payments/iban_list_entry.html.ts',
  'chrome/browser/resources/settings/autofill_page/payments/pay_over_time_issuer_list_entry.html.ts',
  'chrome/browser/resources/settings/autofill_page/payments/credit_card_list_entry.html.ts',
]) {
  const filename = path.join(root, relative);
  if (!fs.existsSync(filename)) throw new Error(`Missing Chromium payment template: ${filename}`);
  let source = fs.readFileSync(filename, 'utf8');
  const marker = 'TMB removes Google Wallet/Payments outbound controls.';
  source = source.replace(
      /^[ \t]*\$\{this\.shouldShowOutlink(?:WithWalletBranding|WithoutWalletBranding)_\(\) \? html`[\s\S]*?` : ''\}\n/gm,
      '');
  source = source.replace(
      /^[ \t]*<cr-icon-button[^>]*\bid="remote(?:Iban|PayOverTimeIssuer|CreditCard)Link"[\s\S]*?<\/cr-icon-button>\n/gm,
      '');
  if (!source.includes(marker)) source = `// ${marker}\n${source}`;
  if (/id="remote(?:Iban|PayOverTimeIssuer|CreditCard)Link"/.test(source)) {
    throw new Error(`${relative}: Google Wallet/Payments link remains`);
  }
  if (source.includes('onRemoteEditClick_')) {
    throw new Error(`${relative}: remote Google payment action remains`);
  }
  fs.writeFileSync(filename, source);
}

edit('chrome/browser/resources/settings/autofill_page/payments/payments_page.html.ts',
    'TMB hides the remote Google card edit action.', [[
      /<button id="menuEditCreditCard" class="dropdown-item"\n          @click="\$\{this\.onMenuEditCreditCardClick_\}">/,
      '<button id="menuEditCreditCard" class="dropdown-item"\n          ?hidden="${!this.activeCreditCard_?.metadata?.isLocal}"\n          @click="${this.onMenuEditCreditCardClick_}">',
      'remote card edit action visibility',
    ]], ['managePaymentMethodsUrl']);

edit('chrome/browser/resources/settings/autofill_page/payments/payments_page.ts',
    'TMB removes remote Google payment edit handlers.', [[
      /^    } else \{\n      this\.onRemoteCreditCardUrlClick_\(\);\n    }/m,
      '    } else {\n      // Remote cards are managed outside TMB; no external action is exposed.\n    }',
      'remote card edit branch',
    ], [
      /^  protected onRemoteCardMenuClick_\(e: RemoteCardMenuClickEvent\) \{[\s\S]*?^  }\n/m,
      '  protected onRemoteCardMenuClick_(_e: RemoteCardMenuClickEvent) {\n    // TMB hides remote Google payment edit actions.\n  }\n',
      'remote card click handler',
    ], [
      /^  private onRemoteCreditCardUrlClick_\(\) \{[\s\S]*?^  }\n/m,
      '',
      'remote card URL handler',
    ], [
      /^  protected onRemoteIbanMenuClick_\(e: RemoteIbanMenuClickEvent\) \{[\s\S]*?^  }\n/m,
      '  protected onRemoteIbanMenuClick_(_e: RemoteIbanMenuClickEvent) {\n    // TMB hides remote Google payment edit actions.\n  }\n',
      'remote IBAN URL handler',
    ]], ['managePaymentMethodsUrl', 'onRemoteCreditCardUrlClick_']);

for (const [relative, method, marker] of [
  ['chrome/browser/resources/settings/autofill_page/payments/credit_card_list_entry.ts', 'onRemoteEditClick_', 'TMB removes the remote Google card action.'],
  ['chrome/browser/resources/settings/autofill_page/payments/iban_list_entry.ts', 'onRemoteEditClick_', 'TMB removes the remote Google IBAN action.'],
  ['chrome/browser/resources/settings/autofill_page/payments/pay_over_time_issuer_list_entry.ts', 'onRemoteEditClick_', 'TMB removes the remote Google issuer action.'],
]) {
  edit(relative, marker, [[
    new RegExp(`^  (?:private|protected) ${method}\\(\\) \\{[\\s\\S]*?^  \\}\\n`, 'm'),
    `  // ${marker}\n`,
    'remote payment click handler',
  ]], ['managePaymentMethodsUrl', 'onRemoteEditClick_']);
}

edit('chrome/browser/resources/settings/autofill_page/payments/pay_over_time_issuer_list_entry.ts',
    'TMB removes the remote Google issuer action.', [[
      /^import \{OpenWindowProxyImpl\} from 'tmb:\/\/resources\/js\/open_window_proxy\.js';\n/m,
      '',
      'unused OpenWindowProxyImpl import',
    ]]);

// Remove links in settings copy while preserving the explanations and labels.
for (const [relative, entries] of [
  ['chrome/app/settings_chromium_strings.grdp', [
    ['https://safebrowsing.google.com/', 'Google Safe Browsing'],
  ]],
  ['chrome/app/settings_strings.grdp', [
    ['https://safebrowsing.google.com/safebrowsing/report_error/', 'report an error'],
  ]],
  ['chrome/app/password_manager_ui_strings.grdp', [
    ["https://support.google.com/chrome/?p=passkeys", 'About passkeys'],
  ]],
]) {
  const filename = path.join(root, relative);
  if (!fs.existsSync(filename)) throw new Error(`Missing Chromium string source: ${filename}`);
  let source = fs.readFileSync(filename, 'utf8');
  const marker = `<!-- TMB removes Google-owned links from ${path.basename(relative)}. -->`;
  for (const [url, label] of entries) {
    if (source.includes(url)) {
      const escapedUrl = url.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      const safeLabel = label.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      const escaped = new RegExp(`<ph name="BEGIN_LINK">&lt;a[^&]*href="${escapedUrl}"[^&]*&gt;</ph>${safeLabel}<ph name="END_LINK">&lt;/a&gt;</ph>`);
      const html = new RegExp(`&lt;a href=['"]${escapedUrl}['"]&gt;${safeLabel}&lt;/a&gt;`);
      if (escaped.test(source)) source = source.replace(escaped, label);
      else if (html.test(source)) source = source.replace(html, label);
      else throw new Error(`${relative}: could not find expected Google link ${url}`);
    }
  }
  if (!source.includes(marker)) source = source.replace(/(<message\b)/, `${marker}\n  $1`);
  fs.writeFileSync(filename, source);
  source = fs.readFileSync(filename, 'utf8');
  if (!source.includes(marker)) throw new Error(`${relative}: marker missing after link removal`);
  for (const [url] of entries) if (source.includes(url)) throw new Error(`${relative}: Google link remains: ${url}`);
}

// Localized Chromium strings override the base GRDP text. Strip Google-owned
// anchors from the same passkey and redirect-loop messages in every locale.
for (const [relativeDir, prefix, ids] of [
  ['chrome/app/resources', 'generated_resources_', ['2901431118738474110']],
  ['components/strings', 'components_strings_', ['8009460986924589054']],
]) {
  const directory = path.join(root, relativeDir);
  if (!fs.existsSync(directory)) throw new Error(`Missing localized strings directory: ${directory}`);
  for (const name of fs.readdirSync(directory)) {
    if (!name.startsWith(prefix) || !name.endsWith('.xtb')) continue;
    const filename = path.join(directory, name);
    let source = fs.readFileSync(filename, 'utf8');
    for (const id of ids) {
      const pattern = new RegExp(`(<translation id="${id}">)([\\s\\S]*?)(<\\/translation>)`);
      const match = source.match(pattern);
      if (!match) continue;
      const cleaned = match[2]
          .replace(/&lt;a\b([\s\S]*?)&gt;([\s\S]*?)&lt;\/a&gt;/gi,
              (all, attributes, text) => /google\./i.test(attributes) ? text : all)
          .replace(/<a\b([^>]*)>([\s\S]*?)<\/a>/gi,
              (all, attributes, text) => /google\./i.test(attributes) ? text : all);
      source = source.replace(pattern, `${match[1]}${cleaned}${match[3]}`);
    }
    if (source !== fs.readFileSync(filename, 'utf8')) fs.writeFileSync(filename, source);
    for (const id of ids) {
      const match = source.match(new RegExp(`(<translation id="${id}">)([\\s\\S]*?)(<\\/translation>)`));
      if (match && /(?:&lt;a|<a)[^&>]*href=[^&>]*google\./i.test(match[2])) {
        throw new Error(`${name}: Google-owned link remains in localized string ${id}`);
      }
    }
  }
}

// Remove destinations that can be reached from omnibox action suggestions.
// Workspace pedals are normally Chrome-branded/testing-only; removing the
// registrations also covers accidental branded configurations.
edit('chrome/browser/ui/omnibox/omnibox_pedal_implementations.cc',
    'TMB removes Google-owned Omnibox pedals.', [[
      /^  add\(new OmniboxPedalSeeChromeTips\(\)\);\n/m,
      '',
      'Chrome Tips Omnibox pedal registration',
    ], [
      /^  if \(testing \|\| BUILDFLAG\(GOOGLE_CHROME_BRANDING\)\) \{\n    add\(new OmniboxPedalCreateGoogleDoc\(\)\);\n    add\(new OmniboxPedalCreateGoogleSheet\(\)\);\n    add\(new OmniboxPedalCreateGoogleSlide\(\)\);\n    add\(new OmniboxPedalCreateGoogleCalendarEvent\(\)\);\n    add\(new OmniboxPedalCreateGoogleSite\(\)\);\n    add\(new OmniboxPedalCreateGoogleKeepNote\(\)\);\n    add\(new OmniboxPedalCreateGoogleForm\(\)\);\n    add\(new OmniboxPedalManageGoogleAccount\(\)\);\n    add\(new OmniboxPedalChangeGooglePassword\(\)\);\n  }\n/m,
      '  // TMB removes Google-owned Omnibox pedals for every build flavor.\n',
      'Chrome-branded Google Omnibox pedal registrations',
    ], [
      /^  add\(new OmniboxPedalFindMyPhone\(\)\);\n/m,
      '',
      'Find My Phone Google pedal registration',
    ], [
      /^  add\(new OmniboxPedalManageGooglePrivacy\(\)\);\n/m,
      '',
      'Google Privacy Omnibox pedal registration',
    ]], [
      'add(new OmniboxPedalSeeChromeTips())',
      'add(new OmniboxPedalFindMyPhone())',
      'add(new OmniboxPedalManageGooglePrivacy())',
      'add(new OmniboxPedalCreateGoogleDoc())',
      'add(new OmniboxPedalManageGoogleAccount())',
    ]);

// The extensions empty-state is a Web Store advertisement. Remove its direct
// anchor, hide the store-category chips across feature-flag variants, and make
// the handlers inert so stale templates cannot open a Google destination.
edit('chrome/browser/resources/extensions_zero_state_promo/zero_state_promo_app.html.ts',
    'TMB removes Google Web Store promotion links.', [[
      /^[ \t]*<a class="extensionIphLink" href="https:\/\/chromewebstore\.google\.com\/">\n[\s\S]*?<\/a>\n/m,
      '        <!-- TMB removes the Google Web Store promotion link. -->\n',
      'extension promo Web Store anchor',
    ]], ['chromewebstore.google.com']);

{
  const relative = 'chrome/browser/resources/extensions_zero_state_promo/zero_state_promo_app.css';
  const filename = path.join(root, relative);
  if (!fs.existsSync(filename)) throw new Error(`Missing Chromium UI source: ${filename}`);
  let source = fs.readFileSync(filename, 'utf8');
  const marker = '/* TMB hides all Google Web Store promotion chips and links. */';
  const rule = '#sectionHeaderContainer,\n#labelContainer { display: none !important; }';
  const ownedRule = /(?:\/\* TMB hides all Google Web Store promotion chips and links\. \*\/\s*)?(?:#sectionHeaderContainer,\s*#labelContainer\s*\{\s*display:\s*none\s*!important;\s*\}\s*)+/g;
  source = source.replace(ownedRule, '').trimEnd();
  source += `\n\n${marker}\n${rule}\n`;
  fs.writeFileSync(filename, source);
  if (!source.includes(marker) || source.split(rule).length !== 2) {
    throw new Error(`${relative}: Google Web Store promo UI is not hidden`);
  }
}

edit('chrome/browser/resources/extensions_zero_state_promo/zero_state_promo_app.ts',
    'TMB disables Google Web Store promotion actions.', [
      ['onChromeWebStoreButtonClick_', 'Chrome Web Store button action'],
      ['onCouponsButtonClick_', 'Web Store coupons action'],
      ['onWritingButtonClick_', 'Web Store writing action'],
      ['onProductivityButtonClick_', 'Web Store productivity action'],
      ['onAiButtonClick_', 'Web Store AI action'],
    ].map(([method, label]) => [
      new RegExp(`^  protected ${method}\\(\\) \\{[\\s\\S]*?^  \\}\\n`, 'm'),
      `  protected ${method}() {\n    // TMB removes ${label}.\n  }\n`,
      label,
    ]).concat([
      [/^  \/\/ TMB removes Chrome Web Store button action\.\n/m, '  protected onChromeWebStoreButtonClick_() {\n    // TMB removes Chrome Web Store button action.\n  }\n', 'Web Store button action stub'],
      [/^  \/\/ TMB removes Web Store coupons action\.\n/m, '  protected onCouponsButtonClick_() {\n    // TMB removes Web Store coupons action.\n  }\n', 'Web Store coupons action stub'],
      [/^  \/\/ TMB removes Web Store writing action\.\n/m, '  protected onWritingButtonClick_() {\n    // TMB removes Web Store writing action.\n  }\n', 'Web Store writing action stub'],
      [/^  \/\/ TMB removes Web Store productivity action\.\n/m, '  protected onProductivityButtonClick_() {\n    // TMB removes Web Store productivity action.\n  }\n', 'Web Store productivity action stub'],
      [/^  \/\/ TMB removes Web Store AI action\.\n/m, '  protected onAiButtonClick_() {\n    // TMB removes Web Store AI action.\n  }\n', 'Web Store AI action stub'],
      [/^import \{browserProxyFactory, WebStoreLinkClicked\} from '\.\/zero_state_promo\.mojom-webui\.js';\n/m, '', 'unused Web Store Mojo import'],
      [/^import type \{BrowserProxy\} from '\.\/zero_state_promo\.mojom-webui\.js';\n/m, '', 'unused Web Store proxy type'],
      [/^  private apiProxy_: BrowserProxy = browserProxyFactory\.getInstance\(\);\n/m, '', 'unused Web Store browser proxy'],
    ]), ['launchWebStoreLink(']);

// Remove external help actions from permission/security bubbles and extension
// installation errors instead of retaining links that open a new tab.
edit('chrome/browser/ui/content_settings/content_setting_bubble_model.cc',
    'TMB removes Google help links from content-setting bubbles.', [[
      /^ContentSettingMixedScriptBubbleModel::ContentSettingMixedScriptBubbleModel\([\s\S]*?^                                      ContentSettingsType::MIXEDSCRIPT\) \{[\s\S]*?^}/m,
      'ContentSettingMixedScriptBubbleModel::ContentSettingMixedScriptBubbleModel(\n' +
          '    Delegate* delegate, content::Page& page)\n' +
          '    : ContentSettingSimpleBubbleModel(delegate,\n' +
          '                                      page,\n' +
          '                                      ContentSettingsType::MIXEDSCRIPT) {\n' +
          '  set_custom_link_enabled(true);\n' +
          '  set_show_learn_more(false);\n' +
          '  SetManageText();\n' +
          '}',
      'mixed-script Google Learn more control',
    ], [
      /^ContentSettingSubresourceFilterBubbleModel::\n    ContentSettingSubresourceFilterBubbleModel\(Delegate\* delegate,\n                                               content::Page& page\)\n    : ContentSettingBubbleModel\(delegate, page\) \{[\s\S]*?^}/m,
      'ContentSettingSubresourceFilterBubbleModel::\n' +
          '    ContentSettingSubresourceFilterBubbleModel(Delegate* delegate,\n' +
          '                                               content::Page& page)\n' +
          '    : ContentSettingBubbleModel(delegate, page) {\n' +
          '  SetTitle();\n' +
          '  SetMessage();\n' +
          '  SetManageText();\n' +
          '  set_done_button_text(l10n_util::GetStringUTF16(IDS_OK));\n' +
          '  set_show_learn_more(false);\n' +
          '  subresource_filter::ContentSubresourceFilterThrottleManager::LogAction(\n' +
          '      subresource_filter::SubresourceFilterAction::kDetailsShown);\n' +
          '}',
      'blocked-ads Google Learn more control',
    ]], []);

editAll('chrome/browser/ui/content_settings/content_setting_bubble_model.cc',
    'TMB disables Google Learn more controls in content-setting bubbles.', [[
      /set_show_learn_more\(true\);/g,
      'set_show_learn_more(false);',
      'content-setting Google Learn more controls',
    ]], ['set_show_learn_more(true)']);

edit('chrome/browser/ui/browser_content_setting_bubble_model_delegate.cc',
    'TMB content-setting help navigation is disabled.', [[
      /^namespace \{\n\/\/ The URL for when the user clicks[\s\S]*?^}  \/\/ namespace\n/m,
      '// TMB removes Google-owned Learn more destination constants.\n',
      'content-setting Google help URLs',
    ], [
      /^void BrowserContentSettingBubbleModelDelegate::ShowLearnMorePage\([\s\S]*?^}\n/m,
      'void BrowserContentSettingBubbleModelDelegate::ShowLearnMorePage(\n' +
          '    ContentSettingsType /*type*/) {\n' +
          '  // TMB removes Google-owned Learn more destinations.\n' +
          '}\n',
      'content-setting external help navigation',
    ]], ['support.google.com']);

edit('chrome/browser/ui/extensions/installation_error_infobar_delegate.cc',
    'TMB removes Google Web Store help from extension errors.', [[
      /^std::u16string InstallationErrorInfoBarDelegate::GetLinkText\(\) const \{[\s\S]*?^}\n/m,
      'std::u16string InstallationErrorInfoBarDelegate::GetLinkText() const {\n' +
          '  // TMB does not offer Google Web Store help from install errors.\n' +
          '  return {};\n' +
          '}\n',
      'extension install error help label',
    ], [
      /^GURL InstallationErrorInfoBarDelegate::GetLinkURL\(\) const \{[\s\S]*?^}\n/m,
      'GURL InstallationErrorInfoBarDelegate::GetLinkURL() const {\n' +
          '  return GURL();\n' +
          '}\n',
      'extension install error help destination',
    ]], ['support.google.com']);

// Downloads had both a literal external anchor and native actions that opened
// Google help pages. Remove the anchor/data and make those actions inert.
edit('chrome/browser/resources/downloads/bypass_warning_confirmation_dialog.html.ts',
    'TMB removes Google help links from download warnings.', [[
      /      <div id="learn-more-link">[\s\S]*?      <\/div>\n/m,
      '      <!-- TMB removes the external download-warning help link. -->\n',
      'download warning help anchor',
    ]], ['blockedLearnMoreUrl']);

edit('chrome/browser/ui/webui/downloads/downloads_ui.cc',
    'TMB does not provide Google download-help URLs.', [[
      /^  source->AddString\("blockedLearnMoreUrl",[\s\S]*?\.spec\(\)\);\n/m,
      '  source->AddString("blockedLearnMoreUrl", "");\n',
      'download warning help URL',
    ]], ['kDownloadBlockedLearnMoreURL']);

{
  const relative = 'chrome/browser/download/download_ui_model.cc';
  const filename = path.join(root, relative);
  if (!fs.existsSync(filename)) throw new Error(`Missing Chromium UI source: ${filename}`);
  let source = fs.readFileSync(filename, 'utf8');
  const marker = '// TMB removes Google download help actions.';
  const functionStart = source.indexOf('void DownloadUIModel::ExecuteCommand(');
  const functionEnd = functionStart < 0 ? -1 : source.indexOf('\n}\n', functionStart);
  if (functionStart < 0 || functionEnd < 0) {
    throw new Error(`${relative}: ExecuteCommand function structure is not recognized`);
  }
  let functionSource = source.slice(functionStart, functionEnd + 3);
  for (const command of [
    'LEARN_MORE_INTERRUPTED',
    'LEARN_MORE_INSECURE_DOWNLOAD',
    'LEARN_MORE_DOWNLOAD_BLOCKED',
  ]) {
    const label = `case DownloadCommands::${command}:`;
    const start = functionSource.indexOf(`    ${label}\n`);
    if (start < 0) throw new Error(`${relative}: missing ${label} in ExecuteCommand`);
    const bodyStart = start + `    ${label}\n`.length;
    const nextCase = functionSource.indexOf('\n    case DownloadCommands::', bodyStart);
    const functionClose = functionSource.indexOf('\n  }', bodyStart);
    const endCandidates = [nextCase, functionClose].filter(index => index >= 0);
    const end = endCandidates.length ? Math.min(...endCandidates) + 1 : -1;
    if (end < 0) throw new Error(`${relative}: cannot locate the end of ${label}`);
    functionSource = functionSource.slice(0, bodyStart) +
        '      // TMB removes Google-owned download help actions.\n' +
        '      break;\n' + functionSource.slice(end);
  }
  source = source.slice(0, functionStart) + functionSource + source.slice(functionEnd + 3);
  if (!source.includes(marker)) source = `${marker}\n${source}`;
  fs.writeFileSync(filename, source);
  for (const command of [
    'LEARN_MORE_INTERRUPTED',
    'LEARN_MORE_INSECURE_DOWNLOAD',
    'LEARN_MORE_DOWNLOAD_BLOCKED',
  ]) {
    const label = `case DownloadCommands::${command}:`;
    const start = functionSource.indexOf(`    ${label}\n`);
    const nextCase = functionSource.indexOf('\n    case DownloadCommands::', start + label.length);
    const body = functionSource.slice(start, nextCase < 0 ? functionSource.length : nextCase);
    if (!body.includes('TMB removes Google-owned download help actions.')) {
      throw new Error(`${relative}: ${label} still has an external help action`);
    }
  }
}

edit('chrome/browser/download/download_commands.cc',
    'TMB removes interrupted-download Google help URLs.', [[
      /^GURL DownloadCommands::GetLearnMoreURLForInterruptedDownload\(\) const \{[\s\S]*?^}\n/m,
      'GURL DownloadCommands::GetLearnMoreURLForInterruptedDownload() const {\n' +
          '  return GURL();\n' +
          '}\n',
      'interrupted-download external help URL',
    ]], ['support.google.com']);

edit('chrome/browser/resources/settings/ai_page/dictation_page.html.ts',
    'TMB removes the dictation Google help link.', [[
      /^          <a id="dictationLearnMoreLabel"[\s\S]*?          <\/a>\n/m,
      '          <!-- TMB removes the external dictation help link. -->\n',
      'dictation help anchor',
    ]], ['support.google.com']);

edit('chrome/browser/resources/settings/ai_page/dictation_page.ts',
    'TMB removes the dictation Google help link.', [[
      /^    dictationLearnMoreLabel: HTMLAnchorElement,\n/m,
      '',
      'dictation help label interface member',
    ]]);

editAll('chrome/browser/resources/settings/ai_page/ai_mode_search_page.html.ts',
    'TMB removes Google help links from the AI search page.', [[
      /<a href="https:\/\/support\.google\.com\/chrome\?p=ai_mode_search"[\s\S]*?<\/a>/gm,
      '',
      'AI search Google help anchors',
    ]], ['support.google.com']);

edit('chrome/browser/resources/settings/ai_page/ai_mode_search_page.ts',
    'TMB removes the AI search Google help action.', [[
      /^  (?:private|protected) onLearnMoreRowClick_\(\) \{[\s\S]*?^  }\n/m,
      '  protected onLearnMoreRowClick_() {\n' +
          '    // TMB removes the external AI search help action.\n' +
          '  }\n',
      'AI search Google help action',
    ], [
      /^import \{OpenWindowProxyImpl\} from 'tmb:\/\/resources\/js\/open_window_proxy\.js';\n/m,
      '',
      'unused AI search OpenWindowProxy import',
    ]], ['support.google.com']);

editAll('chrome/browser/resources/new_tab_page/voice_search_overlay.html',
    'TMB removes Google voice-search help links.', [[
      /^          <a link="(?:learn-more|details)"[\s\S]*?          <\/a>\n/gm,
      '',
      'voice-search Google help anchors',
    ]], ['helpUrl_']);

edit('chrome/browser/resources/new_tab_page/voice_search_overlay.ts',
    'TMB removes Google voice-search help navigation.', [[
      /^  protected accessor helpUrl_: string =[\s\S]*?window\.navigator\.language\}`;\n/m,
      '  protected accessor helpUrl_: string = \'\';\n',
      'voice-search Google help URL',
    ]], ['support.google.com']);

edit('chrome/browser/ui/views/webauthn/passkey_upgrade_bubble_view.cc',
    'TMB removes the Google passkey help link.', [[
      /^  void OnLearnMoreClicked\(\) const \{[\s\S]*?^  }\n/m,
      '  // TMB removes the Google passkey help link.\n',
      'passkey help navigation',
    ], [
      /^  std::u16string learn_more_link_text =\n      l10n_util::GetStringUTF16\(IDS_PASSKEY_UPGRADE_BUBBLE_LEARN_MORE\);[\s\S]*?^          \.Build\(\)\);\n/m,
      '  std::vector<size_t> offsets;\n' +
          '  std::u16string full_text = l10n_util::GetStringFUTF16(\n' +
          '      IDS_PASSKEY_UPGRADE_BUBBLE_DESCRIPTION,\n' +
          '      {base::UTF8ToUTF16(passkey_rp_id), controller_->GetPrimaryAccountEmail(),\n' +
          '       std::u16string()},\n' +
          '      &offsets);\n' +
          '  auto* label = container_->AddChildView(\n' +
          '      views::Builder<views::StyledLabel>()\n' +
          '          .SetProperty(views::kMarginsKey,\n' +
          '                       ChromeLayoutProvider::Get()->GetInsetsMetric(\n' +
          '                           views::INSETS_DIALOG))\n' +
          '          .SetText(std::move(full_text))\n' +
          '          .SetTextContext(views::style::CONTEXT_DIALOG_BODY_TEXT)\n' +
          '          .SetDefaultTextStyle(views::style::STYLE_PRIMARY)\n' +
          '          .Build());\n',
      'passkey help link styling',
    ]], ['support.google.com/chrome/?p=passkeys', 'OnLearnMoreClicked()']);

// Remove additional desktop controls that can still open Google-owned pages.
edit('chrome/browser/ui/toolbar/cast/cast_toolbar_button_util.cc',
    'TMB removes Google destinations from Cast menu actions.', [[
      /^constexpr char kAboutPageUrl\[\] =[\s\S]*?;\n/m,
      '',
      'Cast Google About URL',
    ], [
      /^constexpr char kCastLearnMorePageUrl\[\] =[\s\S]*?;\n/m,
      '',
      'Cast Google Learn more URL',
    ], [
      /^constexpr char kCastHelpCenterPageUrl\[\] =[\s\S]*?;\n/m,
      '',
      'Cast Google Help URL',
    ], [
      /^  cast_action->AddChild\([\s\S]*?\.SetActionId\(kActionMediaRouterHelp\)[\s\S]*?\.Build\(\)\);\n/m,
      '  // TMB removes the Google Cast About, Learn more, and Help actions.\n',
      'Cast Google About/Learn more/Help actions',
    ], [
      /^#if BUILDFLAG\(GOOGLE_CHROME_BRANDING\)\n[\s\S]*?^#endif  \/\/ BUILDFLAG\(GOOGLE_CHROME_BRANDING\)\n/m,
      '',
      'branded Cast issue-report Google action',
    ]], [
      'https://www.google.com/chrome/devices/chromecast/',
      'https://support.google.com/chromecast/',
      'kActionMediaRouterHelp',
      'kChromeUICastFeedbackURL',
    ]);

edit('chrome/browser/ui/dialogs/outdated_upgrade_bubble.cc',
    'TMB prevents the outdated-browser bubble from opening Google Chrome.', [[
      /^const char\* kUpdateBrowserRedirectUrl = "https:\/\/www\.google\.com\/chrome";\n/m,
      '// TMB removes the Google Chrome reinstall destination.\n',
      'Google Chrome reinstall URL',
    ], [
      /^const char\* GetUpdateUrlChannelSuffix\(version_info::Channel channel\) \{[\s\S]*?^}\n\n/m,
      '// TMB removes the Google Chrome channel-specific reinstall URL.\n\n',
      'Google Chrome channel URL helper',
    ], [
      /^void OnDialogAccepted\(content::PageNavigator\* navigator,\n                      bool auto_update_enabled,\n                      const std::string& update_browser_redirect_url\) \{[\s\S]*?^}\n/m,
      'void OnDialogAccepted(content::PageNavigator* /*navigator*/,\n' +
          '                      bool auto_update_enabled,\n' +
          '                      const std::string& /*update_browser_redirect_url*/) {\n' +
          '  if (auto_update_enabled) {\n' +
          '    DCHECK(UpgradeDetector::GetInstance()->is_outdated_install());\n' +
          '    base::RecordAction(\n' +
          '        base::UserMetricsAction("OutdatedUpgradeBubble.Reinstall"));\n' +
          '    return;  // TMB does not send users to Google for reinstall.\n' +
          '#if BUILDFLAG(IS_WIN)\n' +
          '  } else {\n' +
          '    DCHECK(UpgradeDetector::GetInstance()->is_outdated_install_no_au());\n' +
          '    base::RecordAction(\n' +
          '        base::UserMetricsAction("OutdatedUpgradeBubble.EnableAU"));\n' +
          '    if (g_browser_process->local_state()) {\n' +
          '      g_browser_process->local_state()->SetBoolean(\n' +
          '          prefs::kAttemptedToEnableAutoupdate, true);\n' +
          '    }\n' +
          '    base::ThreadPool::PostTask(\n' +
          '        FROM_HERE,\n' +
          '        {base::MayBlock(), base::TaskPriority::BEST_EFFORT,\n' +
          '         base::TaskShutdownBehavior::BLOCK_SHUTDOWN},\n' +
          '        base::BindOnce(&google_update::ElevateIfNeededToReenableUpdates));\n' +
          '#endif  // BUILDFLAG(IS_WIN)\n' +
          '  }\n' +
          '}\n',
      'outdated-browser Google navigation',
    ], [
      /^  auto update_url = std::string\(kUpdateBrowserRedirectUrl\)[\s\S]*?GetUpdateUrlChannelSuffix\(chrome::GetChannel\(\)\);\n/m,
      '  const std::string update_url;  // TMB has no Google reinstall URL.\n',
      'Google reinstall URL construction',
    ]], ['www.google.com/chrome', 'kUpdateBrowserRedirectUrl']);

edit('chrome/browser/ui/views/commerce/price_tracking_email_dialog_view.cc',
    'TMB removes Google help from the price-tracking dialog.', [[
      /^const char kPriceTrackingHelpLink\[\] =[\s\S]*?;\n/m,
      '// TMB removes the Google price-tracking help URL.\n',
      'price-tracking Google help URL',
    ], [
      /^  auto learn_more_text = l10n_util::GetStringUTF16\(\n      IDS_PRICE_TRACKING_EMAIL_CONSENT_LEARN_MORE_LINK_TEXT\);\n\n/m,
      '',
      'price-tracking unused Google help label',
    ], [
      /^  help_label_ = AddChildView\(CreateBodyLabel\(learn_more_text\)\);[\s\S]*?^  help_label_->SetFocusBehavior\(View::FocusBehavior::ACCESSIBLE_ONLY\);\n/m,
      '  // TMB removes the Google Learn more link from this dialog.\n' +
          '  body_label_->SetFocusBehavior(View::FocusBehavior::ACCESSIBLE_ONLY);\n',
      'price-tracking Google help control',
    ], [
      /^void PriceTrackingEmailDialogView::OpenHelpArticle\(\) \{[\s\S]*?^}\n/m,
      'void PriceTrackingEmailDialogView::OpenHelpArticle() {\n' +
          '  // TMB removes the Google help destination.\n' +
          '}\n',
      'price-tracking Google help action',
    ]], ['support.google.com/chrome/?p=price_tracking_desktop']);

edit('chrome/browser/ui/passwords/remote_actor_selection_dialog_controller.cc',
    'TMB removes Google help from remote credential sharing.', [[
      /^constexpr char kRemoteActorDataHandlingHelpUrl\[\] =\n    "https:\/\/support\.google\.com[^"]*";\n/m,
      '// TMB removes the Google remote-credential help URL.\n',
      'remote credential Google help URL',
    ], [
      /^gfx::Range RemoteActorSelectionDialogController::GetSubtitleLinkRange\(\) const \{[\s\S]*?^}\n/m,
      'gfx::Range RemoteActorSelectionDialogController::GetSubtitleLinkRange() const {\n' +
          '  return gfx::Range();  // TMB removes the external help link.\n' +
          '}\n',
      'remote credential help link appearance',
    ], [
      /^GURL RemoteActorSelectionDialogController::GetLearnMoreUrl\(\) const \{[\s\S]*?^}\n/m,
      'GURL RemoteActorSelectionDialogController::GetLearnMoreUrl() const {\n' +
          '  // TMB removes the Google remote-credential help URL.\n' +
          '  return GURL();\n' +
          '}\n',
      'remote credential Google help target',
    ], [
      /^void RemoteActorSelectionDialogController::OnSubtitleLinkClicked\(\) \{[\s\S]*?^}\n/m,
      'void RemoteActorSelectionDialogController::OnSubtitleLinkClicked() {\n' +
          '  // TMB removes the Google help destination.\n' +
          '}\n',
      'remote credential Google help action',
    ]], ['support.google.com', 'kRemoteActorDataHandlingHelpUrl']);

// The Customize Chrome side panel contains direct Web Store/theme controls.
// Hide the controls and retain a native-side no-op guard in case stale UI code
// invokes one of the Mojo handlers.
edit('chrome/browser/resources/side_panel/customize_chrome/categories.html.ts',
    'TMB removes the Chrome Web Store tile from Customize Chrome.', [[
      /^([ \t]*)<div class="tile" tabindex="0" role="button"\n[ \t]*@click="\$\{this\.onChromeWebStoreClick_\}" id="chromeWebStoreTile">[\s\S]*?^\1<\/div>\n/gm,
      '$1<!-- TMB removes the Google Web Store tile. -->\n',
      'Customize Chrome Web Store tile',
    ]], ['onChromeWebStoreClick_', 'chromeWebStoreTile']);

edit('chrome/browser/resources/side_panel/customize_chrome/appearance.html.ts',
    'TMB removes third-party Google Web Store theme links.', [[
      /^<customize-chrome-hover-button id="thirdPartyThemeLinkButton"[\s\S]*?^<\/customize-chrome-hover-button>\n/m,
      '<!-- TMB removes third-party Google Web Store theme links. -->\n',
      'third-party Google theme button',
    ]], ['thirdPartyThemeLinkButton']);

edit('chrome/browser/resources/side_panel/customize_chrome/categories.ts',
    'TMB removes the Google Web Store tile interface.', [[
      /^    chromeWebStoreTile: HTMLElement,\n/m,
      '',
      'unused Google Web Store tile interface member',
    ]], ['chromeWebStoreTile']);

edit('chrome/browser/resources/side_panel/customize_chrome/appearance.ts',
    'TMB removes the third-party theme link interface.', [[
      /^    thirdPartyThemeLinkButton: HTMLButtonElement,\n/m,
      '',
      'unused third-party theme link interface member',
    ]], ['thirdPartyThemeLinkButton']);

{
  const relative = 'chrome/browser/resources/side_panel/customize_chrome/app.css';
  const filename = path.join(root, relative);
  if (!fs.existsSync(filename)) throw new Error(`Missing Chromium UI source: ${filename}`);
  let source = fs.readFileSync(filename, 'utf8');
  const marker = '/* TMB hides Customize Chrome links to Google Web Store. */';
  if (!source.includes(marker)) {
    source += `\n\n${marker}\n#extensions { display: none !important; }\n`;
    fs.writeFileSync(filename, source);
  }
  if (!source.includes('#extensions { display: none !important; }')) {
    throw new Error(`${relative}: Google Web Store promotion cards remain visible`);
  }
}

edit('chrome/browser/ui/webui/side_panel/customize_chrome/customize_chrome_page_handler.cc',
    'TMB disables native Google Web Store navigation from Customize Chrome.', [[
      /^void CustomizeChromePageHandler::OpenChromeWebStore\(\) \{[\s\S]*?^}\n/m,
      'void CustomizeChromePageHandler::OpenChromeWebStore() {\n' +
          '  // TMB removes Google Web Store navigation.\n' +
          '}\n',
      'Customize Chrome Web Store home action',
    ], [
      /^void CustomizeChromePageHandler::OpenThirdPartyThemePage\([\s\S]*?^}\n/m,
      'void CustomizeChromePageHandler::OpenThirdPartyThemePage(\n' +
          '    const std::string& /*theme_id*/) {\n' +
          '  // TMB removes Google Web Store theme navigation.\n' +
          '}\n',
      'third-party theme Web Store action',
    ], [
      /^void CustomizeChromePageHandler::OpenChromeWebStoreCategoryPage\([\s\S]*?^}\n/m,
      'void CustomizeChromePageHandler::OpenChromeWebStoreCategoryPage(\n' +
          '    side_panel::mojom::ChromeWebStoreCategory /*category*/) {\n' +
          '  // TMB removes Google Web Store category navigation.\n' +
          '}\n',
      'Web Store category action',
    ], [
      /^void CustomizeChromePageHandler::OpenChromeWebStoreCollectionPage\([\s\S]*?^}\n/m,
      'void CustomizeChromePageHandler::OpenChromeWebStoreCollectionPage(\n' +
          '    side_panel::mojom::ChromeWebStoreCollection /*collection*/) {\n' +
          '  // TMB removes Google Web Store collection navigation.\n' +
          '}\n',
      'Web Store collection action',
    ], [
      /^void CustomizeChromePageHandler::OpenChromeWebStoreHomePage\(\) \{[\s\S]*?^}\n/m,
      'void CustomizeChromePageHandler::OpenChromeWebStoreHomePage() {\n' +
          '  // TMB removes Google Web Store navigation.\n' +
          '}\n',
      'Web Store home page action',
    ]], ['chromewebstore.google.com']);

console.log('TMB Google-owned browser UI links removed and verified.');
