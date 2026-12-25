#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const path = require('node:path');

function edit(root, relative, transform, required = true) {
  const target = path.join(root, relative);
  if (!fs.existsSync(target)) {
    if (required) throw new Error(`patch source not found: ${target}`);
    return;
  }
  const before = fs.readFileSync(target, 'utf8');
  const after = transform(before, target);
  if (after !== before) fs.writeFileSync(target, after);
}

function removeBetween(text, start, end) {
  const left = text.indexOf(start);
  if (left < 0) return text;
  const right = text.indexOf(end, left + start.length);
  if (right < 0) throw new Error(`end anchor is missing: ${end}`);
  return text.slice(0, left) + text.slice(right);
}

function removeFunction(text, signature, replacement = '') {
  const start = text.indexOf(signature);
  if (start < 0) return text;
  const opening = text.indexOf('{', start);
  if (opening < 0) throw new Error(`function body not found: ${signature}`);
  let depth = 0, state = 'code';
  for (let i = opening; i < text.length; i += 1) {
    const ch = text[i], next = text[i + 1] || '';
    if (state === 'code') {
      if (ch === '"') state = 'string';
      else if (ch === "'") state = 'char';
      else if (ch === '/' && next === '/') { state = 'line'; i += 1; }
      else if (ch === '/' && next === '*') { state = 'block'; i += 1; }
      else if (ch === '{') depth += 1;
      else if (ch === '}' && --depth === 0) return text.slice(0, start) + replacement + text.slice(i + 1);
    } else if (state === 'string' || state === 'char') {
      if (ch === '\\') i += 1;
      else if ((state === 'string' && ch === '"') || (state === 'char' && ch === "'")) state = 'code';
    } else if (state === 'line' && ch === '\n') state = 'code';
    else if (state === 'block' && ch === '*' && next === '/') { state = 'code'; i += 1; }
  }
  throw new Error(`unmatched function body: ${signature}`);
}

function disableSplit(root) {
  edit(root, 'chrome/browser/ui/tabs/tab_menu_model.cc', s => removeBetween(s,
    '  if (!tab_strip_->GetSplitForTab(index).has_value()) {\n',
    '  if (base::FeatureList::IsEnabled(features::kTabGroupsFocusing) &&\n'));
  edit(root, 'chrome/browser/ui/views/tabs/shared/new_tab_button_menu_model.cc', s => {
    const marker = 'void NewTabButtonMenuModel::AddNewSplitTabItem() {';
    return s.includes(marker) ? removeFunction(s, marker, 'void NewTabButtonMenuModel::AddNewSplitTabItem() {}') : s;
  });
  const context = 'chrome/browser/renderer_context_menu/render_view_context_menu.cc';
  edit(root, context, s => removeBetween(s,
    '    if (show_open_in_new_tab) {\n      // Opening a link in split view should also go through the same\n',
    '#endif\n\n    if (params_.link_url.is_valid()) {\n'));
  edit(root, context, s => s.replace(
    '#endif  // !BUILDFLAG(IS_ANDROID)\n\n// Resolves a blink::FrameToken from a renderer process to its corresponding\n',
    '// Resolves a blink::FrameToken from a renderer process to its corresponding\n'));
  edit(root, context, s => removeBetween(s,
    '#if !BUILDFLAG(IS_ANDROID)\nstd::pair<int, const gfx::VectorIcon*> GetOpenLinkInSplitStringAndIcon(\n',
    '// Resolves a blink::FrameToken from a renderer process to its corresponding\n'));
  const removeBookmark = s => s
    .replace(/^[ \t]*AddItem\(IDC_BOOKMARK_BAR_OPEN_SPLIT_VIEW,\n[ \t]*IDS_BOOKMARK_BAR_OPEN_IN_SPLIT_VIEW\);\n/gm, '')
    .replace(/^[ \t]*if \(bookmarks\.size\(\) == 1 && bookmarks\.front\(\)->is_url\(\)\) \{\n[ \t]*AddItem\(IDC_BOOKMARK_BAR_OPEN_SPLIT_VIEW\);\n[ \t]*\}\n/gm, '');
  edit(root, 'chrome/browser/ui/bookmarks/bookmark_context_menu_controller.cc', removeBookmark);
  edit(root, 'chrome/browser/ui/webui/side_panel/bookmarks/bookmarks_page_handler.cc', removeBookmark);
  edit(root, 'chrome/browser/resources/side_panel/bookmarks/power_bookmarks_context_menu.ts', s => s
    .replace(/^[ \t]*OPEN_SPLIT_VIEW = 11,\n/gm, '')
    .replace('    ];\n\n    }\n\n    menuItems.push(...this.getIncognitoAndIsolatedMenuItems_());', '    ];\n\n    menuItems.push(...this.getIncognitoAndIsolatedMenuItems_());')
    .replace(/    if \(bookmarkCount === 1 && firstBookmark\.url\) \{\n      menuItems\.push\(\{\n        id: MenuItemId\.OPEN_SPLIT_VIEW,\n[\s\S]*?\n    \}\n\n(?=    menuItems\.push\(\.\.\.this\.getIncognitoAndIsolatedMenuItems_\(\)\);\n)/, '')
    .replace(/      case MenuItemId\.OPEN_SPLIT_VIEW:\n[\s\S]*?(?=      case MenuItemId\.ADD_TO_BOOKMARKS_BAR:\n)/, ''));
  edit(root, 'chrome/browser/resources/bookmarks/command_manager.ts', s => s
    .replace('      case Command.OPEN_NEW_WINDOW:\n      case Command.OPEN_SPLIT_VIEW:\n        return false;\n', '      case Command.OPEN_NEW_WINDOW:\n        return itemIds.size > 0;\n      case Command.OPEN_SPLIT_VIEW:\n        return false;\n')
    .replace('          Command.OPEN_SPLIT_VIEW,\n', '')
    .replace('              Command.OPEN_NEW_GROUP,\n', '            Command.OPEN_NEW_GROUP,\n'));
  edit(root, 'chrome/browser/resources/settings/appearance_page/appearance_page.html.ts', s => removeBetween(s,
    '  <settings-toggle-button class="hr" id="splitViewDragAndDrop"\n', '</settings-toggle-button>\n'));
  edit(root, 'chrome/browser/ui/views/frame/multi_contents_view.cc', s => s
    .replace('  is_drag_drop_pref_enabled_ =\n      browser_view_->GetProfile()->GetPrefs()->GetBoolean(\n          prefs::kSplitViewDragAndDropEnabled);', '  is_drag_drop_pref_enabled_ = false;  // TMB removes split view.')
    .replace('  is_drag_drop_pref_enabled_ =\n      browser_view_->GetProfile()->GetPrefs()->GetBoolean(\n          prefs::kSplitViewDragAndDropEnabled);\n  InvalidateLayout();', '  is_drag_drop_pref_enabled_ = false;  // TMB removes split view.\n  InvalidateLayout();'));
  const accelerator = [
    '#if BUILDFLAG(IS_WIN) || BUILDFLAG(IS_LINUX)',
    '    accelerators->emplace_back(AcceleratorMapping(',
    '        {ui::VKEY_N, ui::EF_SHIFT_DOWN | ui::EF_ALT_DOWN, IDC_NEW_SPLIT_TAB}));',
    '#elif BUILDFLAG(IS_CHROMEOS)',
    '    accelerators->emplace_back(',
    '        AcceleratorMapping({ui::VKEY_N, ui::EF_CONTROL_DOWN | ui::EF_ALT_DOWN,',
    '                            IDC_NEW_SPLIT_TAB}));',
    '#endif', '',
  ].join('\n');
  edit(root, 'chrome/browser/ui/accelerator_table.cc', s => s.replace(accelerator, ''));
  edit(root, 'chrome/browser/ui/cocoa/accelerators_cocoa.mm', s => s.replace(
    '    {IDC_NEW_SPLIT_TAB, ui::EF_COMMAND_DOWN | ui::EF_ALT_DOWN, ui::VKEY_N},\n', ''));
  edit(root, 'chrome/browser/ui/cocoa/main_menu_builder.mm', s => s.replace(
    '              Item(IDS_TAB_CXMENU_ADD_TAB_TO_NEW_SPLIT)\n                  .command_id(IDC_NEW_SPLIT_TAB),\n', ''));
  edit(root, 'chrome/browser/ui/webui/side_panel/customize_chrome/customize_toolbar/customize_toolbar_handler.cc', s => s
    .replace('    case kActionSplitTab:\n      return side_panel::customize_chrome::mojom::ActionId::kSplitTab;\n', '')
    .replace('    case side_panel::customize_chrome::mojom::ActionId::kSplitTab:\n      return kActionSplitTab;\n', '')
    .replace('    case kActionSplitTab:\n      prefs()->SetBoolean(prefs::kPinSplitTabButton, pin);\n      break;\n', '')
    .replace(/  pref_change_registrar_\.Add\(\n      prefs::kPinSplitTabButton,\n[\s\S]*?(?=\}\n\nCustomizeToolbarHandler::~CustomizeToolbarHandler\(\))/, '')
    .replace(/  auto split_tab_action = side_panel::customize_chrome::mojom::Action::New\([\s\S]*?(?=  const auto add_action =\n)/, ''));
  edit(root, 'chrome/browser/ui/tmb_removed_actions.h', s => {
    const marker = 'inline bool TmbRemovedAction(actions::ActionId id) {\n  switch (id) {\n';
    if (s.includes(marker) && !s.includes('    case kActionSplitTab:\n')) s = s.replace(marker, marker + '    case kActionSplitTab:\n', 1);
    return s;
  });
  edit(root, 'chrome/browser/ui/browser_command_controller.cc', s => s
    .replace('    case IDC_NEW_SPLIT_TAB:\n      if (!browser_->tab_strip_model()->GetActiveTab()->IsSplit()) {\n        NewSplitTab(browser_, split_tabs::SplitTabLayout::kSideBySide,\n                    split_tabs::SplitTabCreatedSource::kKeyboardShortcut);\n      }\n      break;\n', '    case IDC_NEW_SPLIT_TAB:\n      break;  // TMB removes split view.\n')
    .replace('  command_updater_->UpdateCommandEnabled(\n      IDC_NEW_SPLIT_TAB,\n      browser_->GetType() == BrowserWindowInterface::Type::TYPE_NORMAL);\n', '  command_updater_->UpdateCommandEnabled(IDC_NEW_SPLIT_TAB, false);\n'));
  const disableCreation = s => {
    for (const signature of ['void NewSplitTab(BrowserWindowInterface* browser,\n', 'void TabStripModel::ExecuteAddToNewSplitCommand(\n']) {
      if (!s.includes(signature)) continue;
      const start = s.indexOf(signature), body = s.indexOf(' {\n', start) + 3, end = s.indexOf('\n}\n', body);
      if (end < 0) throw new Error(`split function end is missing: ${signature}`);
      const statements = signature.startsWith('void NewSplitTab')
        ? '  static_cast<void>(browser);\n  static_cast<void>(layout);\n  static_cast<void>(source);\n'
        : '  static_cast<void>(context_index);\n  static_cast<void>(layout);\n';
      s = s.slice(0, body) + statements + '  // TMB removes split view.\n' + s.slice(end);
    }
    return s.replace('  // TMB removes split view.\n\n}', '  // TMB removes split view.\n}');
  };
  edit(root, 'chrome/browser/ui/browser_commands.cc', disableCreation);
  edit(root, 'chrome/browser/ui/tabs/tab_strip_model.cc', disableCreation);
  const removeRecent = s => s
    .replace(/        case sessions::tab_restore::Type::SPLIT: \{\n          auto& split =\n              static_cast<const sessions::tab_restore::Split&>\(\*entry\);\n          BuildLocalSplitItem\(split, \+\+last_local_model_index_\);\n          break;\n        \}\n/g, '        case sessions::tab_restore::Type::SPLIT:\n          break;\n')
    .replace('    if (added_count == kMaxLocalEntries) {\n      break;\n    }\n\n    RecentTabItem item = BuildEntryItem(*entry);', '    if (added_count == kMaxLocalEntries) {\n      break;\n    }\n    if (entry->type == sessions::tab_restore::Type::SPLIT) {\n      continue;\n    }\n\n    RecentTabItem item = BuildEntryItem(*entry);');
  edit(root, 'chrome/browser/ui/tabs/recent_tabs_sub_menu_model.cc', removeRecent);
  edit(root, 'chrome/browser/ui/tabs/recent_tabs_builder.cc', removeRecent);
  edit(root, 'chrome/browser/ui/webui/tab_search/tab_search_page_handler.cc', s => {
    const start = '      case sessions::tab_restore::Type::SPLIT: {\n';
    if (!s.includes(start)) return s;
    const left = s.indexOf(start), endMarker = '        recently_closed_item_count += 1;\n        break;\n      }\n', end = s.indexOf(endMarker, left);
    if (end < 0) throw new Error('tab search split restore block end is missing');
    return s.slice(0, left) + '      case sessions::tab_restore::Type::SPLIT:\n        break;\n' + s.slice(end + endMarker.length);
  });
}

function disableVerticalTabs(root) {
  edit(root, 'chrome/browser/ui/tabs/tab_menu_model.cc', s => {
    const marker = '    case TabStripModel::CommandTogglePinned:\n';
    if (s.includes(marker) && !s.includes('    case TabStripModel::CommandToggleVertical:\n')) s = s.replace(marker, marker + '    case TabStripModel::CommandToggleVertical:\n', 1);
    return removeBetween(s,
      '  if (controller) {\n    AddSeparator(ui::NORMAL_SEPARATOR);\n    const int switch_to_horizontal_id =\n',
      "  // Append extension items for the 'tab' context if the feature is enabled.\n");
  });
  edit(root, 'chrome/browser/ui/views/frame/system_menu_model_builder.cc', s => removeBetween(s,
    '    model->AddSeparator(ui::NORMAL_SEPARATOR);\n\n    const int switch_to_horizontal_id =\n',
    '  }\n\n  if (chrome::CanOpenTaskManager()) {\n'));
  edit(root, 'chrome/browser/ui/cocoa/main_menu_builder.mm', s => s.replace(
    '               Item(IDS_SWITCH_TO_VERTICAL_TAB_MAC)\n                   .command_id(IDC_TOGGLE_VERTICAL_TABS),\n              Item(IDS_VERTICAL_TABS_VIEW_MENU_TOGGLE_COLLAPSE)\n                  .command_id(IDC_TOGGLE_VERTICAL_TABS_COLLAPSE)\n                  .key_equivalent(@"L", NSEventModifierFlagCommand),\n', ''));
  edit(root, 'chrome/browser/ui/cocoa/accelerators_cocoa.mm', s => s.replace(
    '    {IDC_TOGGLE_VERTICAL_TABS_COLLAPSE, ui::EF_COMMAND_DOWN | ui::EF_SHIFT_DOWN,\n     ui::VKEY_L},\n', ''));
  edit(root, 'chrome/browser/ui/accelerator_table.cc', s => s.replace(
    '    {ui::VKEY_L, ui::EF_SHIFT_DOWN | ui::EF_PLATFORM_ACCELERATOR,\n     IDC_TOGGLE_VERTICAL_TABS_COLLAPSE},\n', ''));
  edit(root, 'chrome/browser/ui/browser_actions.cc', s => s.replace(
    '          .SetAccelerator(ui::Accelerator(\n              ui::VKEY_L, ui::EF_SHIFT_DOWN | ui::EF_PLATFORM_ACCELERATOR))\n', ''));
  edit(root, 'chrome/browser/ui/browser_command_controller.cc', s => s.replace(
    '  command_updater_->UpdateCommandEnabled(IDC_TOGGLE_VERTICAL_TABS, true);\n'
    + '  command_updater_->UpdateCommandEnabled(IDC_VERTICAL_TABS_SEND_FEEDBACK, true);\n'
    + '  command_updater_->UpdateCommandEnabled(\n      IDC_TOGGLE_VERTICAL_TABS_EXPAND_ON_HOVER, true);\n'
    + '  command_updater_->UpdateCommandEnabled(IDC_TOGGLE_VERTICAL_TABS_COLLAPSE,\n                                         true);\n',
    '  command_updater_->UpdateCommandEnabled(IDC_TOGGLE_VERTICAL_TABS, false);\n'
    + '  command_updater_->UpdateCommandEnabled(\n      IDC_VERTICAL_TABS_SEND_FEEDBACK, false);\n'
    + '  command_updater_->UpdateCommandEnabled(\n      IDC_TOGGLE_VERTICAL_TABS_EXPAND_ON_HOVER, false);\n'
    + '  command_updater_->UpdateCommandEnabled(\n      IDC_TOGGLE_VERTICAL_TABS_COLLAPSE, false);\n'));
  edit(root, 'chrome/browser/ui/tmb_removed_actions.h', s => {
    const marker = '    case kActionToggleVerticalTabs:\n';
    const cases = '    case kActionToggleCollapseVertical:\n    case kActionVerticalTabsSendFeedback:\n';
    if (s.includes(marker) && !s.includes(cases)) s = s.replace(marker, marker + cases, 1);
    const search = '    case kActionContentContextSearchLensForImage:\n';
    if (s.includes(search) && !s.includes('    case kActionContentContextSearchWebForImage:\n')) s = s.replace(search, '    case kActionContentContextSearchWebForImage:\n' + search, 1);
    return s;
  });
  edit(root, 'chrome/browser/renderer_context_menu/render_view_context_menu.cc', s => {
    const marker = 'void RenderViewContextMenu::AppendSearchWebForImageItems() {\n';
    const guard = '  if (GetSearchForImageIdc() == IDC_CONTENT_CONTEXT_SEARCHWEBFORIMAGE) {\n    return;\n  }\n\n';
    return s.includes(marker) && !s.includes(guard) ? s.replace(marker, marker + guard) : s;
  });
}

function replaceOnce(text, oldValue, newValue, label, optional = false) {
  const count = text.split(oldValue).length - 1;
  if (count !== 1) {
    if (optional && count === 0) return text;
    throw new Error(`expected one ${label}; found ${count}`);
  }
  return text.replace(oldValue, newValue);
}

function removePasskeysAndInternalUrls(root) {
  const relative = 'content/browser/webauth/authenticator_common_impl.cc';
  let text = fs.readFileSync(path.join(root, relative), 'utf8');
  function replaceFunction(signature, nextSignature, body, marker) {
    if (text.includes(marker)) return;
    const start = text.indexOf(signature), end = text.indexOf(nextSignature, start);
    if (start < 0 || end < 0) throw new Error(`${relative}: function boundary missing: ${signature}`);
    const block = text.slice(start, end), brace = block.indexOf('{');
    if (brace < 0) throw new Error(`${relative}: function body missing: ${signature}`);
    text = text.slice(0, start) + block.slice(0, brace) + `{\n${body}\n}\n\n` + text.slice(end);
  }
  replaceFunction('void AuthenticatorCommonImpl::IsUvpaaAvailableInternal(',
    'void AuthenticatorCommonImpl::IsUserVerifyingPlatformAuthenticatorAvailable(',
    '  // TMB does not advertise a platform passkey authenticator.\n  (void)caller_origin;\n  (void)is_get_client_capabilities_call;\n  std::move(callback).Run(false);',
    'TMB does not advertise a platform passkey authenticator.');
  replaceFunction('void AuthenticatorCommonImpl::IsConditionalMediationAvailable(',
    'void AuthenticatorCommonImpl::\n    ContinueIsConditionalMediationAvailableAfterOverrideCheck(',
    '  // TMB does not offer conditional passkey autofill.\n  (void)caller_origin;\n  std::move(callback).Run(false);',
    'TMB does not offer conditional passkey autofill.');
  replaceFunction('void AuthenticatorCommonImpl::IsHybridTransportSupported(',
    'void AuthenticatorCommonImpl::IsUvpaaAvailableInternal(',
    '  // TMB does not offer cross-device passkey transport.\n  std::move(callback).Run(false);',
    'TMB does not offer cross-device passkey transport.');

  const newCreate = '  // TMB disables all WebAuthn public-key credential creation, including\n'
    + '  // passkeys, security keys, and payment credentials.\n  {\n'
    + '    std::move(callback).Run(blink::mojom::AuthenticatorStatus::NOT_ALLOWED_ERROR,\n'
    + '                            nullptr, nullptr);\n    return;\n  }\n';
  if (!text.includes('TMB disables all WebAuthn public-key credential creation') &&
      !text.includes('TMB rejects all WebAuthn credential creation.')) {
    const oldPolicies = [
      '  // TMB disables discoverable passkeys but keeps non-resident security keys.\n'
      + '  const bool tmb_requests_resident_credential =\n      options->is_conditional ||\n'
      + '      (options->authenticator_selection &&\n       options->authenticator_selection->resident_key !=\n'
      + '           device::ResidentKeyRequirement::kDiscouraged);\n'
      + '  if (!options->is_payment_credential_creation &&\n      tmb_requests_resident_credential) {\n'
      + '    std::move(callback).Run(blink::mojom::AuthenticatorStatus::NOT_ALLOWED_ERROR,\n'
      + '                            nullptr, nullptr);\n    return;\n  }\n',
      '  // TMB does not offer browser passkeys or WebAuthn security-key flows.\n'
      + '  if (!options->is_payment_credential_creation) {\n'
      + '    std::move(callback).Run(blink::mojom::AuthenticatorStatus::NOT_ALLOWED_ERROR,\n'
      + '                            nullptr, nullptr);\n    return;\n  }\n',
      '  if (req_state_) {\n'
      + '    std::move(callback).Run(blink::mojom::AuthenticatorStatus::PENDING_REQUEST,\n'
      + '                            nullptr, nullptr);\n    return;\n  }\n'
      + '  req_state_ = std::make_unique<RequestState>();\n',
    ];
    const old = oldPolicies.find(candidate => text.includes(candidate));
    if (!old) throw new Error(`${relative}: MakeCredential insertion point missing`);
    text = text.replace(old, newCreate + old);
  }
  text = text.replaceAll('blink::mojom::ResidentKeyRequirement::DISCOURAGED', 'device::ResidentKeyRequirement::kDiscouraged');
  if (!text.includes('TMB rejects all WebAuthn credential creation.')) {
    replaceFunction('void AuthenticatorCommonImpl::MakeCredential(',
      'void AuthenticatorCommonImpl::ContinueMakeCredentialAfterRpIdCheck(',
      '  // TMB rejects all WebAuthn credential creation.\n  (void)caller_origin;\n'
      + '  (void)options;\n  (void)payment_options;\n  callback = base::BindOnce(\n'
      + '      &AuthenticatorCommonImpl::GetMetricsWrappedMakeCredentialCallback,\n'
      + '      weak_factory_.GetWeakPtr(), std::move(callback));\n  std::move(callback).Run(\n'
      + '      blink::mojom::AuthenticatorStatus::NOT_ALLOWED_ERROR, nullptr, nullptr);',
      'TMB rejects all WebAuthn credential creation.');
  }
  if (!text.includes('TMB disables all WebAuthn public-key authentication')) {
    const oldPolicies = [
      '  // TMB blocks discoverable passkeys, while keeping password and\n'
      + '  // allow-listed non-resident security-key flows.\n'
      + '  if (public_key_options && payment_options.is_null() &&\n'
      + '      (options->mediation == Mediation::CONDITIONAL ||\n'
      + '       options->mediation == Mediation::AMBIENT ||\n'
      + '       public_key_options->allow_credentials.empty())) {\n'
      + '    std::move(callback).Run(AuthenticatorImpl::MakeGetAssertionResponse(\n'
      + '        blink::mojom::AuthenticatorStatus::NOT_ALLOWED_ERROR, nullptr, nullptr));\n'
      + '    return;\n  }\n',
      '  // TMB blocks public-key credentials, while keeping password-only flows.\n'
      + '  if (public_key_options && payment_options.is_null()) {\n'
      + '    std::move(callback).Run(AuthenticatorImpl::MakeGetAssertionResponse(\n'
      + '        blink::mojom::AuthenticatorStatus::NOT_ALLOWED_ERROR, nullptr, nullptr));\n'
      + '    return;\n  }\n',
      '  if (req_state_) {\n'
      + '    std::move(callback).Run(AuthenticatorImpl::MakeGetAssertionResponse(\n'
      + '        blink::mojom::AuthenticatorStatus::PENDING_REQUEST, nullptr, nullptr));\n'
      + '    return;\n  }\n\n  if (!public_key_options) {\n',
    ];
    const old = oldPolicies.find(candidate => text.includes(candidate));
    if (!old) throw new Error(`${relative}: GetCredential insertion point missing`);
    const newGet = '  // TMB disables all WebAuthn public-key authentication, including\n'
      + '  // passkeys, security keys, and payment credentials. Password-only flows remain.\n'
      + '  if (public_key_options) {\n'
      + '    std::move(callback).Run(AuthenticatorImpl::MakeGetAssertionResponse(\n'
      + '        blink::mojom::AuthenticatorStatus::NOT_ALLOWED_ERROR, nullptr, nullptr));\n'
      + '    return;\n  }\n';
    text = text.replace(old, newGet + old);
  }
  text = text.replace('  // TMB disables all WebAuthn public-key authentication, including',
    '// TMB rejects all public-key authentication. TMB disables all WebAuthn public-key authentication, including');
  const capabilitiesStart = text.indexOf('void AuthenticatorCommonImpl::GetClientCapabilities(');
  if (capabilitiesStart >= 0) {
    const capabilitiesEnd = text.indexOf('\n}\n', capabilitiesStart);
    if (capabilitiesEnd < 0) throw new Error(`${relative}: GetClientCapabilities end missing`);
    let body = text.slice(capabilitiesStart, capabilitiesEnd);
    body = body.replace('  // TMB reports no WebAuthn client capabilities.\n', '');
    if (!body.includes('TMB reports passkey-specific capabilities disabled.')) {
      body = body.replace('  // IsPPAA is computed based on the results of IsUVPAA and HybridTransport.',
        '  // TMB reports passkey-specific capabilities disabled.\n'
        + '  // IsPPAA is computed based on the results of IsUVPAA and HybridTransport.');
    }
    body = body.replace('MakeCapability(client_capabilities::kRelatedOrigins, false)',
      'MakeCapability(client_capabilities::kRelatedOrigins, true)')
      .replace('MakeCapability(client_capabilities::kImmediateGet, true)',
        'MakeCapability(client_capabilities::kImmediateGet, false)');
    for (const name of ['kConditionalCreate', 'kAmbientGet', 'kSignalAllAcceptedCredentials',
      'kSignalCurrentUserDetails', 'kSignalUnknownCredential']) {
      body = body.replace(`MakeCapability(client_capabilities::${name}, true)`,
        `MakeCapability(client_capabilities::${name}, false)`);
    }
    text = text.slice(0, capabilitiesStart) + body + text.slice(capabilitiesEnd);
  }
  fs.writeFileSync(path.join(root, relative), text);

  const replacements = [
    ['chrome/browser/renderer_context_menu/render_view_context_menu.cc',
      '       {IDC_CONTENT_CONTEXT_AUTOFILL_FALLBACK_PASSWORDS_USE_PASSKEY_FROM_ANOTHER_DEVICE,\n        152},\n       {IDC_CONTENT_CONTEXT_USE_PASSKEY_FROM_ANOTHER_DEVICE, 153},\n', '', 'TMB removes passkey context menu commands.', true],
    ['chrome/browser/ui/autofill/autofill_context_menu_manager.cc',
      '  const bool add_passkey_from_another_device_option =\n'
      + '      webauthn::IsPasskeyFromAnotherDeviceContextMenuEnabled(\n'
      + '          delegate_->GetRenderFrameHost(), params_.form_renderer_id.value(),\n'
      + '          params_.field_renderer_id.value());\n', '', 'TMB removes passkey fallback menu predicate.', true],
    ['chrome/browser/ui/autofill/autofill_context_menu_manager.cc',
      '  if (add_passkey_from_another_device_option) {\n'
      + '    menu_model_->AddItemWithStringId(\n'
      + '        IDC_CONTENT_CONTEXT_AUTOFILL_FALLBACK_PASSWORDS_USE_PASSKEY_FROM_ANOTHER_DEVICE,\n'
      + '        IDS_CONTENT_CONTEXT_AUTOFILL_FALLBACK_PASSWORDS_USE_PASSKEY_FROM_ANOTHER_DEVICE);\n'
      + '  }\n', '', 'TMB removes passkey fallback menu item.', true],
    ['chrome/browser/resources/settings/route.ts',
      '    // <if expr="is_win or is_macosx">\n    r.PASSKEYS = r.AUTOFILL.createChild(\'/passkeys\');\n    // </if>\n', '', 'TMB removes Settings passkeys route.', true],
    ['chrome/browser/resources/settings/autofill_page/autofill_page_index.html.ts',
      '<if expr="is_win or is_macosx">\n  <settings-passkeys-page slot="view" id="passkeys" data-parent-view-id="parent"\n'
      + '      route-path="${this.routes_.PASSKEYS.path}">\n  </settings-passkeys-page>\n</if>\n\n', '', 'TMB removes Settings passkeys view.', true],
    ['chrome/browser/resources/settings/autofill_page/autofill_page_index.ts',
      '        // <if expr="is_win or is_macosx">\n        case routes.PASSKEYS:\n'
      + '          this.$.viewManager.switchView(\n              \'passkeys\', \'no-animation\', \'no-animation\');\n'
      + '          break;\n        // </if>\n', '', 'TMB removes Settings passkeys route handler.', true],
    ['chrome/browser/resources/settings/lazy_load.ts',
      '// <if expr="is_win or is_macosx">\nimport \'./autofill_page/passwords/passkeys_page.js\';\n// </if>\n', '', 'TMB removes Settings passkeys component import.', true],
    ['chrome/browser/resources/settings/autofill_page/autofill_page.ts',
      '          {\n            id: YourSavedInfoDataChip.PASSKEYS,\n            label: this.i18n(\'passkeysLabel\'),\n'
      + '            icon: \'settings20:passkey\',\n            isVisibleWhenNoEntitiesOfTypeExists: () => true,\n          },\n', '', 'TMB removes Saved Info passkeys chip.', true],
    ['chrome/browser/resources/settings/autofill_page/autofill_page.ts',
      '          this.setChipCount_(\n              YourSavedInfoDataChip.PASSKEYS, count.passkeyCount);\n', '', 'TMB removes Saved Info passkey count chip.', true],
    ['chrome/browser/resources/password_manager/settings_section.html',
      '  <pref-toggle-button id="passkeyUpgradeToggle"\n'
      + '      label="$i18n{passkeyUpgradeSettingsToggleLabel}"\n'
      + '      sub-label="$i18n{passkeyUpgradeSettingsToggleSubLabel}"\n'
      + '      pref-key="credentials_enable_automatic_passkey_upgrades"\n'
      + '      ?hidden="${!this.credentialsEnableServicePref_?.value}">\n  </pref-toggle-button>\n', '', 'TMB removes passkey upgrade toggle.', true],
    ['chrome/browser/resources/password_manager/settings_section.html',
      '  <if expr="is_win or is_macosx">\n    ${this.hasPasskeys_ ? html`\n'
      + '      <cr-link-row id="managePasskeysRow" external\n          class="cr-row settings-cr-link-row" @click="${this.onManagePasskeysClick_}"\n'
      + '          label="$i18n{managePasskeysLabel}">\n      </cr-link-row>\n    ` : \'\'}\n  </if>\n', '', 'TMB removes Password Manager manage-passkeys link.', true],
    ['chrome/browser/ui/webui/password_manager/notification_cards_handler.cc',
      '  notification_cards_.push_back(std::make_unique<PasskeyUnlockPromo>(\n'
      + '      webauthn::PasskeyUnlockManagerFactory::GetForProfile(profile)));\n', '', 'TMB removes passkey unlock promo card.', true],
  ];
  for (const [file, oldValue, newValue, marker, optional] of replacements) edit(root, file, s => {
    if (s.includes(marker)) return s;
    return replaceOnce(s, oldValue, newValue, marker, optional);
  });
  edit(root, 'content/public/browser/webui_config_map.cc', s => {
    const allow = '    if (host != "settings" && host != "flags" && host != "gpu" &&\n'
      + '        host != "downloads" && host != "history" &&\n'
      + '        host != "newtab" && host != "new-tab-page" &&\n'
      + '        host != "new-tab-page-third-party" && host != "resources" &&\n'
      + '        host != "theme" && host != "favicon" && host != "favicon2") return nullptr;';
    if (!s.includes(allow)) throw new Error('WebUI config allowlist has drifted; inspect before changing it');
    if (s.includes('TMB rejects unsupported internal diagnostic hosts.')) return s;
    return s.replace(allow, allow + '\n    // TMB rejects unsupported internal diagnostic hosts.\n'
      + '    // gcm-internals, chrome-urls, version, and other diagnostics are excluded.');
  });
  console.log('TMB passkey/security-key UI and unsupported internal URL routes removed.');
}

const [action, rootArg] = process.argv.slice(2);
if (!action || !rootArg) {
  console.error('Usage: tmb-source-patches.cjs disable-split|disable-vertical-tabs|remove-passkeys CHROMIUM_SRC');
  process.exit(2);
}
try {
  const root = path.resolve(rootArg);
  if (action === 'disable-split') disableSplit(root);
  else if (action === 'disable-vertical-tabs') disableVerticalTabs(root);
  else if (action === 'remove-passkeys') removePasskeysAndInternalUrls(root);
  else throw new Error(`unsupported patch action: ${action}`);
} catch (error) {
  console.error(`${action}: ${error.message}`);
  process.exitCode = 1;
}
