#!/bin/bash
# TMB network policy: default-deny everything except HTTPS on port 443.
#
# - https://host:443 is always allowed.
# - Every other origin (http, ws, wss, any other port, including loopback)
#   must be added explicitly in Settings -> Allowed URL as scheme+host+port.
# - Entries match exactly: scheme, host and effective port; there are no
#   implicit loopback exceptions and no scheme-class aliasing.
#
# The Settings form is a compact row: scheme <select>, host/IPv4, port.
set -euo pipefail

if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB NETWORK POLICY' "$0" "$@"
fi
src="${1:?usage: port_policy_tmb.sh chromium-src}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Replace one literal block, preserving existing files when already patched.
patch_block() {
  local file="$1" marker="$2"
  if grep -Fq -- "$marker" "$file"; then return; fi
  awk -v anchor_file="$work/anchor" -v body_file="$work/body" '
    BEGIN {
      while ((getline line < anchor_file) > 0) anchor = anchor line "\n";
      close(anchor_file);
      while ((getline line < body_file) > 0) body = body line "\n";
      close(body_file);
    }
    { source = source $0 "\n" }
    END {
      position = index(source, anchor);
      if (!length(anchor) || !position) exit 3;
      printf "%s%s%s", substr(source, 1, position - 1), body,
             substr(source, position + length(anchor));
    }
  ' "$file" > "$work/edited" || {
    printf 'error: TMB network policy anchor missing in %s\n' "$file" >&2
    return 1
  }
  if ! cmp -s "$work/edited" "$file"; then cat "$work/edited" > "$file"; fi
}

# Replace text from START through END (both literal, END inclusive).
replace_range() {
  local file="$1" start="$2" end="$3" replacement_file="$4"
  awk -v start="$start" -v end="$end" -v body_file="$replacement_file" '
    BEGIN {
      while ((getline line < body_file) > 0) body = body line "\n";
      close(body_file);
    }
    !skipping && index($0, start) { printf "%s", body; skipping = 1; next }
    skipping { if (index($0, end)) skipping = 0; next }
    { print }
    END { if (skipping) exit 3 }
  ' "$file" > "$work/edited" || {
    printf 'error: TMB network policy range missing in %s\n' "$file" >&2
    return 1
  }
  if ! cmp -s "$work/edited" "$file"; then cat "$work/edited" > "$file"; fi
}

prefs="$src/chrome/browser/prefs/browser_prefs.cc"
cat > "$work/anchor" <<'CPP'
  TRACE_EVENT0("browser", "chrome::RegisterProfilePrefs");
CPP
cat > "$work/body" <<'CPP'
  TRACE_EVENT0("browser", "chrome::RegisterProfilePrefs");
  registry->RegisterListPref("tmb.allowed_nonstandard_port_origins");
CPP
patch_block "$prefs" 'registry->RegisterListPref("tmb.allowed_nonstandard_port_origins")'

client="$src/chrome/browser/chrome_content_browser_client.cc"
cat > "$work/anchor" <<'CPP'
#include "net/base/features.h"
CPP
cat > "$work/body" <<'CPP'
#include "net/base/features.h"
#include "net/base/net_errors.h"
CPP
patch_block "$client" '#include "net/base/net_errors.h"'
cat > "$work/anchor" <<'CPP'
#include "net/ssl/client_cert_store.h"
CPP
cat > "$work/body" <<'CPP'
#include "net/ssl/client_cert_store.h"
#include "net/url_request/redirect_info.h"
CPP
patch_block "$client" '#include "net/url_request/redirect_info.h"'

# Replace the previously patched throttle (port-only policy) in place.
cat > "$work/throttle" <<'CPP'
// TMB default-denies every network origin except HTTPS on port 443. Settings
// can grant an exact scheme+host+port exception (https, http, wss, ws). There
// are no implicit loopback exceptions and no scheme-class aliasing.
class TmbNonstandardPortThrottle final : public blink::URLLoaderThrottle {
 public:
  explicit TmbNonstandardPortThrottle(PrefService* prefs) : prefs_(prefs) {}

  void WillStartRequest(network::ResourceRequest* request, bool* defer) override {
    CheckURL(request->url);
  }

  void WillRedirectRequest(
      net::RedirectInfo* redirect_info,
      const network::mojom::URLResponseHead& response_head,
      bool* defer,
      network::HttpRequestHeadersUpdateParams* headers_update_params) override {
    CheckURL(redirect_info->new_url);
  }

 private:
  bool IsDefaultAllowed(const GURL& url) const {
    return url.SchemeIs("https") && url.EffectiveIntPort() == 443;
  }

  bool IsAllowedException(const GURL& url) const {
    for (const auto& value :
         prefs_->GetList("tmb.allowed_nonstandard_port_origins")) {
      if (!value.is_string()) continue;
      const GURL allowed(value.GetString());
      if (!allowed.is_valid()) continue;
      if (allowed.scheme() == url.scheme() && allowed.host() == url.host() &&
          allowed.EffectiveIntPort() == url.EffectiveIntPort()) {
        return true;
      }
    }
    return false;
  }

  void CheckURL(const GURL& url) {
    const bool network_url = url.SchemeIs("http") || url.SchemeIs("https") ||
                             url.SchemeIs("ws") || url.SchemeIs("wss");
    if (!network_url || IsDefaultAllowed(url) || IsAllowedException(url))
      return;
    delegate_->CancelWithError(
        net::ERR_UNSAFE_PORT,
        "TMB allows only HTTPS on port 443 unless this scheme, host and port "
        "are added in Settings");
  }

  raw_ptr<PrefService> prefs_;
};
CPP
# Replace the previously patched throttle (port-only policy) in place, or add
# it after the AI-manager key on a fresh tree. The whole class span is replaced
# so a changed body never leaves a stray closing brace behind.
python3 - "$client" "$work/throttle" <<'PY'
import sys

path, body_path = sys.argv[1], sys.argv[2]
text = open(path).read()
body = open(body_path).read().rstrip('\n') + '\n'
class_marker = ('class TmbNonstandardPortThrottle final '
                ': public blink::URLLoaderThrottle {')
start = text.find(class_marker)
if start < 0:
    anchor = 'const char kAIManagerUserDataKey[] = "ai_manager";\n'
    if anchor not in text:
        raise SystemExit('TMB throttle insertion anchor missing')
    text = text.replace(anchor, anchor + '\n' + body, 1)
else:
    # Absorb the TMB comment block immediately above the class.
    line_start = text.rfind('\n', 0, start) + 1
    while line_start > 0:
        prev_start = text.rfind('\n', 0, line_start - 1) + 1
        if not text[prev_start:line_start].startswith('//'):
            break
        line_start = prev_start
    tail_marker = '  raw_ptr<PrefService> prefs_;\n};'
    tail = text.find(tail_marker, start)
    if tail < 0:
        raise SystemExit('TMB throttle tail missing')
    text = text[:line_start] + body + text[tail + len(tail_marker):]
open(path, 'w').write(text)
PY

cat > "$work/anchor" <<'CPP'
  if (profile->IsTopChromeWebUIProfile()) {
    return result;
  }

  ChromeNavigationUIData* chrome_navigation_ui_data =
      static_cast<ChromeNavigationUIData*>(navigation_ui_data);
CPP
cat > "$work/body" <<'CPP'
  if (profile->IsTopChromeWebUIProfile()) {
    return result;
  }

  result.push_back(
      std::make_unique<TmbNonstandardPortThrottle>(profile->GetPrefs()));

  ChromeNavigationUIData* chrome_navigation_ui_data =
      static_cast<ChromeNavigationUIData*>(navigation_ui_data);
CPP
patch_block "$client" 'std::make_unique<TmbNonstandardPortThrottle>(profile->GetPrefs())'

settings="$src/chrome/browser/ui/webui/settings/settings_ui.cc"
cat > "$work/anchor" <<'CPP'
#include "ui/webui/tracked_element/tracked_element_handler_document_singleton.h"
CPP
cat > "$work/body" <<'CPP'
#include "ui/webui/tracked_element/tracked_element_handler_document_singleton.h"
#include "url/gurl.h"
CPP
patch_block "$settings" '#include "url/gurl.h"'

if ! grep -Fq 'class TmbPortExceptionsHandler final' "$settings"; then
  cat > "$work/anchor" <<'CPP'
namespace settings {
CPP
  cat > "$work/body" <<'CPP'
namespace {

constexpr char kTmbAllowedPortOriginsPref[] =
    "tmb.allowed_nonstandard_port_origins";

class TmbPortExceptionsHandler final : public content::WebUIMessageHandler {
 public:
  void RegisterMessages() override {
    web_ui()->RegisterMessageCallback(
        "tmbGetAllowedPortOrigins",
        base::BindRepeating(&TmbPortExceptionsHandler::HandleGet,
                            base::Unretained(this)));
    web_ui()->RegisterMessageCallback(
        "tmbAddAllowedPortOrigin",
        base::BindRepeating(&TmbPortExceptionsHandler::HandleAdd,
                            base::Unretained(this)));
    web_ui()->RegisterMessageCallback(
        "tmbRemoveAllowedPortOrigin",
        base::BindRepeating(&TmbPortExceptionsHandler::HandleRemove,
                            base::Unretained(this)));
  }

 private:
  PrefService* GetPrefs() {
    return Profile::FromWebUI(web_ui())->GetPrefs();
  }

  void HandleGet(const base::ListValue& args) {
    AllowJavascript();
    ResolveJavascriptCallback(
        args[0],
        base::Value(GetPrefs()->GetList(kTmbAllowedPortOriginsPref).Clone()));
  }

  void HandleAdd(const base::ListValue& args) {
    AllowJavascript();
    if (args.size() < 2 || !args[1].is_string()) {
      ResolveJavascriptCallback(args[0], base::Value(false));
      return;
    }
    const GURL url(args[1].GetString());
    const bool scheme_ok = url.SchemeIs("http") || url.SchemeIs("https") ||
                           url.SchemeIs("ws") || url.SchemeIs("wss");
    if (!url.is_valid() || !scheme_ok || !url.has_host() ||
        url.host().find(':') != std::string::npos || url.has_username() ||
        url.has_password() || url.path() != "/" || url.has_query() ||
        url.has_ref() || url.EffectiveIntPort() < 1 ||
        url.EffectiveIntPort() > 65535 ||
        (url.SchemeIs("https") && url.EffectiveIntPort() == 443)) {
      ResolveJavascriptCallback(args[0], base::Value(false));
      return;
    }
    const std::string origin = url.DeprecatedGetOriginAsURL().spec();
    base::ListValue values =
        GetPrefs()->GetList(kTmbAllowedPortOriginsPref).Clone();
    for (const auto& value : values) {
      if (value.is_string() && value.GetString() == origin) {
        ResolveJavascriptCallback(args[0], base::Value(true));
        return;
      }
    }
    values.Append(origin);
    GetPrefs()->SetList(kTmbAllowedPortOriginsPref, std::move(values));
    ResolveJavascriptCallback(args[0], base::Value(true));
  }

  void HandleRemove(const base::ListValue& args) {
    AllowJavascript();
    if (args.size() < 2 || !args[1].is_string()) {
      ResolveJavascriptCallback(args[0], base::Value(false));
      return;
    }
    base::ListValue values;
    for (const auto& value : GetPrefs()->GetList(kTmbAllowedPortOriginsPref)) {
      if (!value.is_string() || value.GetString() != args[1].GetString())
        values.Append(value.Clone());
    }
    GetPrefs()->SetList(kTmbAllowedPortOriginsPref, std::move(values));
    ResolveJavascriptCallback(args[0], base::Value(true));
  }
};

}  // namespace

namespace settings {

CPP
  patch_block "$settings" 'class TmbPortExceptionsHandler final'
fi
if ! grep -Fq '^namespace settings {$' "$settings"; then
  python3 - "$settings" <<'PY_NS'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
marker = '}  // namespace\n\n\nnamespace {\n\nstd::string_view GetAiSettingsSection('
repl = '}  // namespace\n\nnamespace settings {\n\nnamespace {\n\nstd::string_view GetAiSettingsSection('
if marker in s:
    p.write_text(s.replace(marker, repl, 1))
PY_NS
fi

# Replace the whole Add handler so older trees (URL + port form) and fresh
# clones converge on the exact scheme/host/port rules, including ws/wss.
python3 - "$settings" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
if '// TMB validates exact scheme, host and port origins.' not in text:
    start = text.find('  void HandleAdd(const base::ListValue& args) {')
    end = text.find('  void HandleRemove(const base::ListValue& args) {', start)
    if start < 0 or end < 0:
        raise SystemExit('TMB Add handler anchors missing')
    handler = '''  void HandleAdd(const base::ListValue& args) {
    AllowJavascript();
    // TMB validates exact scheme, host and port origins.
    if (args.size() < 2 || !args[1].is_string()) {
      ResolveJavascriptCallback(args[0], base::Value(false));
      return;
    }
    const GURL url(args[1].GetString());
    const bool scheme_ok = url.SchemeIs("http") || url.SchemeIs("https") ||
                           url.SchemeIs("ws") || url.SchemeIs("wss");
    if (!url.is_valid() || !scheme_ok || !url.has_host() || !url.has_port() ||
        url.host().find(':') != std::string::npos || url.has_username() ||
        url.has_password() || url.path() != "/" || url.has_query() ||
        url.has_ref() || url.EffectiveIntPort() < 1 ||
        url.EffectiveIntPort() > 65535 ||
        (url.SchemeIs("https") && url.EffectiveIntPort() == 443)) {
      ResolveJavascriptCallback(args[0], base::Value(false));
      return;
    }
    const std::string origin = url.DeprecatedGetOriginAsURL().spec();
    base::ListValue values =
        GetPrefs()->GetList(kTmbAllowedPortOriginsPref).Clone();
    for (const auto& value : values) {
      if (value.is_string() && value.GetString() == origin) {
        ResolveJavascriptCallback(args[0], base::Value(true));
        return;
      }
    }
    values.Append(origin);
    GetPrefs()->SetList(kTmbAllowedPortOriginsPref, std::move(values));
    ResolveJavascriptCallback(args[0], base::Value(true));
  }

'''
    text = text[:start] + handler + text[end:]
    open(path, 'w').write(text)
    print('TMB port validation rewritten for exact-origin rules.')
PY

cat > "$work/anchor" <<'CPP'
  Profile* profile = Profile::FromWebUI(web_ui);
  content::WebUIDataSource* html_source =
CPP
cat > "$work/body" <<'CPP'
  Profile* profile = Profile::FromWebUI(web_ui);
  AddSettingsPageUIHandler(std::make_unique<TmbPortExceptionsHandler>());
  content::WebUIDataSource* html_source =
CPP
patch_block "$settings" 'make_unique<TmbPortExceptionsHandler>()'

# Compact Settings form: scheme dropdown + host/IPv4 + port in one row.
main="$src/chrome/browser/resources/settings/settings_main/settings_main.ts"
cat > "$work/anchor" <<'TS'
import {assert} from 'tmb://resources/js/assert.js';
TS
cat > "$work/body" <<'TS'
import {assert} from 'tmb://resources/js/assert.js';
import {sendWithPromise} from 'tmb://resources/js/cr.js';
TS
patch_block "$main" "import {sendWithPromise} from 'tmb://resources/js/cr.js';"
cat > "$work/anchor" <<'TS'
  override connectedCallback() {
    super.connectedCallback();

    this.setAttribute('role', 'main');
TS
cat > "$work/body" <<'TS'
  private tmbPortExceptionsInitialized_ = false;

  override connectedCallback() {
    super.connectedCallback();
    this.initializeTmbPortExceptions_();

    this.setAttribute('role', 'main');
TS
patch_block "$main" 'this.initializeTmbPortExceptions_();'

cat > "$work/ts" <<'TS'
  private initializeTmbPortExceptions_() {
    if (this.tmbPortExceptionsInitialized_ || !this.shadowRoot) return;
    const form = this.shadowRoot.querySelector<HTMLFormElement>('#tmbPortForm');
    const list = this.shadowRoot.querySelector<HTMLUListElement>('#tmbPortExceptions');
    const status = this.shadowRoot.querySelector<HTMLElement>('#tmbPortStatus');
    if (!form || !list || !status) return;
    this.tmbPortExceptionsInitialized_ = true;

    const refresh = async () => {
      list.replaceChildren();
      const origins = await sendWithPromise<string[]>('tmbGetAllowedPortOrigins');
      for (const origin of origins) {
        const item = document.createElement('li');
        const label = document.createElement('span');
        label.textContent = origin;
        const remove = document.createElement('button');
        remove.type = 'button';
        remove.textContent = 'Remove';
        remove.addEventListener('click', async () => {
          await sendWithPromise<boolean>('tmbRemoveAllowedPortOrigin', origin);
          await refresh();
        });
        item.append(label, remove);
        list.append(item);
      }
    };

    form.addEventListener('submit', async event => {
      event.preventDefault();
      const schemeInput = this.shadowRoot.querySelector<HTMLSelectElement>('#tmbPortScheme');
      const hostInput = this.shadowRoot.querySelector<HTMLInputElement>('#tmbPortHost');
      const portInput = this.shadowRoot.querySelector<HTMLInputElement>('#tmbPortNumber');
      if (!schemeInput || !hostInput || !portInput) return;
      try {
        const scheme = schemeInput.value;
        const host = hostInput.value.trim();
        const port = Number(portInput.value);
        if (!['https', 'http', 'wss', 'ws'].includes(scheme) || !host ||
            host.includes('/') || host.includes(':') || !Number.isInteger(port) ||
            port < 1 || port > 65535 || (scheme === 'https' && port === 443)) {
          throw new Error('Pick https/http/wss/ws, an IPv4 or hostname, and a port (https:443 is already allowed).');
        }
        const origin = `${scheme}://${host}:${port}/`;
        const saved = await sendWithPromise<boolean>('tmbAddAllowedPortOrigin', origin);
        if (!saved) throw new Error('Could not add this origin.');
        status.textContent = `Allowed: ${origin}`;
        hostInput.value = '';
        await refresh();
      } catch (error) {
        status.textContent = error instanceof Error ? error.message : 'Invalid origin.';
      }
    });
    void refresh();
  }
TS
# Install or refresh the controller as one span so the method that follows it
# keeps its declaration line (replace_range would consume the anchor line).
python3 - "$main" "$work/ts" <<'PY'
import sys

path, body_path = sys.argv[1], sys.argv[2]
text = open(path).read()
body = open(body_path).read().rstrip('\n') + '\n'
start = text.find('  private initializeTmbPortExceptions_() {')
anchor = '  private onInSearchModeChanged_(inSearchMode: boolean) {'
if start >= 0:
    end = text.find(anchor, start)
    if end < 0:
        raise SystemExit('TMB port UI end anchor missing')
    text = text[:start] + body + '\n' + text[end:]
else:
    end = text.find(anchor)
    if end < 0:
        raise SystemExit('TMB port UI insertion anchor missing')
    text = text[:end] + body + '\n' + text[end:]
open(path, 'w').write(text)
PY

router="$src/chrome/browser/resources/settings/router.ts"
cat > "$work/anchor" <<'TS'
  BASIC: Route;
TS
cat > "$work/body" <<'TS'
  BASIC: Route;
  TMB_PAGES: Route;
  TMB_ALLOWED_PORTS: Route;
TS
patch_block "$router" 'TMB_PAGES: Route;'
cat > "$work/anchor" <<'TS'
  TMB_ALLOWED_PORTS: Route;
TS
cat > "$work/body" <<'TS'
  TMB_ALLOWED_PORTS: Route;
  TMB_LOCKED_SETTINGS: Route;
TS
patch_block "$router" 'TMB_LOCKED_SETTINGS: Route;'
route="$src/chrome/browser/resources/settings/route.ts"
# Normalize the TMB routes in one span: add them on a fresh tree, keep an older
# tree's Allowed URL label current, and always ensure Locked settings exists.
python3 - "$route" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
allowed = ("  r.TMB_ALLOWED_PORTS = r.BASIC.createSection(\n"
           "      '/allowedPorts', 'tmbAllowedPorts', 'Allowed URL');\n")
locked = ("  r.TMB_LOCKED_SETTINGS = r.BASIC.createSection(\n"
          "      '/lockedSettings', 'tmbLockedSettings', 'Locked settings');\n")
pages = ("  r.TMB_PAGES = r.BASIC.createSection(\n"
         "      '/tmbPages', 'tmbPages', 'TMB pages');\n")
start = text.find('  r.TMB_ALLOWED_PORTS = r.BASIC.createSection(')
if start >= 0:
    end = text.find(');', start) + 2
    tail = text[end:]
    if 'r.TMB_LOCKED_SETTINGS =' not in tail:
        tail = '\n' + locked + '\n' + tail.lstrip('\n')
    text = text[:start] + allowed + tail
else:
    anchor = "  r.BASIC = new Route('/');\n"
    if anchor not in text:
        raise SystemExit('TMB route insertion anchor missing')
    text = text.replace(anchor, anchor + pages + allowed + locked, 1)
open(path, 'w').write(text)
PY

menu="$src/chrome/browser/resources/settings/settings_menu/settings_menu.html.ts"
cat > "$work/anchor" <<'HTML'
    <a role="menuitem" id="about-menu" href="/help" class="cr-nav-menu-item">
HTML
cat > "$work/body" <<'HTML'
    <a role="menuitem" id="tmb-pages-menu" href="/tmbPages"
        class="cr-nav-menu-item">
      <cr-icon icon="settings:search"></cr-icon>
      TMB pages
      <cr-ripple></cr-ripple>
    </a>
    <a role="menuitem" id="tmb-ports-menu" href="/allowedPorts" class="cr-nav-menu-item">
      <cr-icon icon="settings:security"></cr-icon>
      Allowed URL
      <cr-ripple></cr-ripple>
    </a>
    <a role="menuitem" id="about-menu" href="/help" class="cr-nav-menu-item">
HTML
patch_block "$menu" 'id="tmb-pages-menu"'
cat > "$work/anchor" <<'HTML'
    <a role="menuitem" id="tmb-ports-menu" href="/allowedPorts" class="cr-nav-menu-item">
HTML
cat > "$work/body" <<'HTML'
    <a role="menuitem" id="tmb-locked-settings-menu" href="/lockedSettings"
        class="cr-nav-menu-item">
      <cr-icon icon="settings:security"></cr-icon>
      Locked settings
      <cr-ripple></cr-ripple>
    </a>
    <a role="menuitem" id="tmb-ports-menu" href="/allowedPorts" class="cr-nav-menu-item">
HTML
patch_block "$menu" 'id="tmb-locked-settings-menu"'
sed 's/^          Allowed URL and port exceptions$/          Allowed URL/' "$menu" > "$work/edited"
if ! cmp -s "$work/edited" "$menu"; then cat "$work/edited" > "$menu"; fi

cat > "$work/anchor" <<'TS'
            '[slot=view] > *:not(dom-if)'));
TS
cat > "$work/body" <<'TS'
            '[slot=view]:not(.tmb-custom-page) > *:not(dom-if)'));
TS
patch_block "$main" "'[slot=view]:not(.tmb-custom-page) > *:not(dom-if)'"

printf 'TMB network policy (HTTPS:443 default, exact allowlist) applied.\n'
