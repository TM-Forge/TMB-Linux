#!/usr/bin/env bash
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB CONTENT SHIELDS' "$0" "$@"
fi
src="$1"
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
edit() {
  local file="$1"; shift
  sed "$@" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
insert() {
  local file="$1" anchor="$2" marker="$3" body="$4"
  grep -Fq "$marker" "$file" && return 0
  awk -v anchor="$anchor" -v body="$body" '
    !done && index($0,anchor) {
      while((getline line<body)>0) print line;
      close(body); done=1
    }
    {print}
    END {if(!done)exit 3}
  ' "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
include() {
  local file="$1" header="$2"
  grep -Fq "#include \"$header\"" "$file" && return 0
  edit "$file" -e "0,/#include /s@#include @#include \"$header\"\n#include @"
}
cat > "$work/content_header" <<'CPP'
// TMB's native CSS selector matcher and independently authored site adapter.
#ifndef CHROME_RENDERER_TMB_CONTENT_FILTER_H_
#define CHROME_RENDERER_TMB_CONTENT_FILTER_H_
#include <set>
#include <string>
#include <string_view>
namespace tmb::content_filter {
struct CosmeticRule {
  std::string_view scope;
  std::string_view selector;
  int kind;  // 0 hide, 1 exception, 2 disable generic, 3 disable all CSS.
  int tracking;  // 0 EasyList (ads), 1 EasyPrivacy (tracking).
};
inline const CosmeticRule kCosmeticRules[] = {
  {"", "", 1, 0},
CPP
for spec in ads:easylist tracking:easyprivacy; do
  IFS=: read -r group list <<< "$spec"
  awk -v rule_group="$group" -f "$root/scripts/compile_cosmetic_tmb.awk" \
      "$root/assets/tmb/blocklists/$list.txt" >> "$work/cosmetic_rules"
done
LC_ALL=C sort -u "$work/cosmetic_rules" |
  awk -F '\t' '
    function quote(s, out, i, c) {
      out = "std::string_view(\""
      for(i=1;i<=length(s);i++) {
        c=substr(s,i,1)
        if(c=="\\")out=out "\\\\"
        else if(c=="\"")out=out "\\\""
        else out=out c
      }
      return out "\", " length(s) ")"
    }
    NF==4 {printf "  {%s, %s, %s, %s},\n", quote($1),quote($2),$3,$4}
  ' >> "$work/content_header"
printf '};\ninline constexpr std::string_view kTmbCosmeticEngineScript = R"TMB_CE(\n' >> "$work/content_header"
cat "$root/scripts/tmb_cosmetic_engine.js" >> "$work/content_header"
printf '\n)TMB_CE";\n' >> "$work/content_header"
cat "$root/scripts/tmb_cosmetic_runtime.h" >> "$work/content_header"
copy_changed "$work/content_header" "$src/chrome/renderer/tmb_content_filter.h"

# Trusted request types are attached before URLRequest starts. Fetch Metadata
# headers are absent for some HTTP/worker requests and are not a reliable API.
copy_changed "$root/scripts/tmb_request_metadata.h" "$src/net/url_request/tmb_request_metadata.h"
net_gn="$src/net/BUILD.gn"
if ! grep -Fq '"url_request/tmb_request_metadata.h",' "$net_gn"; then
  edit "$net_gn" -e '/    "url_request\/url_request_job_factory.cc",/a\    "url_request/tmb_request_metadata.h",'
fi
factory="$src/net/url_request/url_request_job_factory.cc"
if ! grep -Fq 'request.GetUserData(&net::tmb::kRequestMetadataKey)' "$factory"; then
  edit "$factory" -e '/^net::tmb::RequestType TmbRequestType(const URLRequest\& request) {$/a\  if (auto* metadata = static_cast<net::tmb::RequestMetadata*>(\n          request.GetUserData(\&net::tmb::kRequestMetadataKey)))\n    return metadata->type;'
fi
loader="$src/services/network/url_loader.cc"
include "$loader" 'net/url_request/tmb_request_metadata.h'
cat > "$work/request_type" <<'CPP'
  net::tmb::RequestType tmb_type = net::tmb::RequestType::kOther;
  switch (request_destination_) {
    case mojom::RequestDestination::kDocument:
      tmb_type = net::tmb::RequestType::kDocument; break;
    case mojom::RequestDestination::kFrame:
    case mojom::RequestDestination::kIframe:
    case mojom::RequestDestination::kFencedframe:
      tmb_type = net::tmb::RequestType::kSubdocument; break;
    case mojom::RequestDestination::kScript:
    case mojom::RequestDestination::kWorker:
    case mojom::RequestDestination::kSharedWorker:
    case mojom::RequestDestination::kServiceWorker:
    case mojom::RequestDestination::kAudioWorklet:
    case mojom::RequestDestination::kPaintWorklet:
      tmb_type = net::tmb::RequestType::kScript; break;
    case mojom::RequestDestination::kImage:
      tmb_type = net::tmb::RequestType::kImage; break;
    case mojom::RequestDestination::kStyle:
    case mojom::RequestDestination::kXslt:
      tmb_type = net::tmb::RequestType::kStylesheet; break;
    case mojom::RequestDestination::kFont:
      tmb_type = net::tmb::RequestType::kFont; break;
    case mojom::RequestDestination::kAudio:
    case mojom::RequestDestination::kVideo:
    case mojom::RequestDestination::kTrack:
      tmb_type = net::tmb::RequestType::kMedia; break;
    case mojom::RequestDestination::kObject:
    case mojom::RequestDestination::kEmbed:
      tmb_type = net::tmb::RequestType::kObject; break;
    case mojom::RequestDestination::kEmpty:
      tmb_type = net::tmb::RequestType::kXmlHttpRequest; break;
    case mojom::RequestDestination::kReport:
      tmb_type = net::tmb::RequestType::kPing; break;
    default:
      break;
  }
  url_request_->SetUserData(&net::tmb::kRequestMetadataKey,
      std::make_unique<net::tmb::RequestMetadata>(tmb_type));
CPP
insert "$loader" '  // Set up UserData (pointing to `this`) first.' \
  'net::tmb::RequestType tmb_type' "$work/request_type"

mojom="$src/chrome/common/chrome_render_frame.mojom"
if grep -Fq 'SetTmbShields(bool block_ads);' "$mojom"; then
  edit "$mojom" -e 's/  SetTmbShields(bool block_ads);/  SetTmbShields(bool block_ads, bool block_tracking, bool runtime_database, string cosmetic_css, string procedural_rules, string csp_header);/'
elif grep -Fq 'SetTmbShields(bool block_ads, bool runtime_database, string cosmetic_css);' "$mojom"; then
  edit "$mojom" -e 's/  SetTmbShields(bool block_ads, bool runtime_database, string cosmetic_css);/  SetTmbShields(bool block_ads, bool block_tracking, bool runtime_database, string cosmetic_css, string procedural_rules, string csp_header);/'
elif grep -Fq 'SetTmbShields(bool block_ads, bool runtime_database, string cosmetic_css, string procedural_rules);' "$mojom"; then
  edit "$mojom" -e 's/  SetTmbShields(bool block_ads, bool runtime_database, string cosmetic_css, string procedural_rules);/  SetTmbShields(bool block_ads, bool block_tracking, bool runtime_database, string cosmetic_css, string procedural_rules, string csp_header);/'
elif grep -Fq 'SetTmbShields(bool block_ads, bool runtime_database, string cosmetic_css, string procedural_rules, string csp_header);' "$mojom"; then
  edit "$mojom" -e 's/  SetTmbShields(bool block_ads, bool runtime_database, string cosmetic_css, string procedural_rules, string csp_header);/  SetTmbShields(bool block_ads, bool block_tracking, bool runtime_database, string cosmetic_css, string procedural_rules, string csp_header);/'
elif ! grep -Fq 'SetTmbShields(bool block_ads, bool block_tracking, bool runtime_database, string cosmetic_css, string procedural_rules, string csp_header);' "$mojom"; then
  edit "$mojom" -e '/^interface ChromeRenderFrame {$/a\  // Native TMB content filtering follows the profile Shields switches.\n  SetTmbShields(bool block_ads, bool block_tracking, bool runtime_database, string cosmetic_css, string procedural_rules, string csp_header);'
fi
renderer_h="$src/chrome/renderer/chrome_render_frame_observer.h"
if ! grep -Fq 'void DidCreateDocumentElement() override;' "$renderer_h"; then
  edit "$renderer_h" -e '/  void DidCreateNewDocument() override;/a\  void DidCreateDocumentElement() override;'
fi
if grep -Fq 'void SetTmbShields(bool block_ads) override;' "$renderer_h"; then
  edit "$renderer_h" -e 's/  void SetTmbShields(bool block_ads) override;/  void SetTmbShields(bool block_ads, bool block_tracking, bool runtime_database, const std::string\& cosmetic_css, const std::string\& procedural_rules, const std::string\& csp_header) override;/' \
    -e 's/  bool tmb_ads_enabled_ = true;/  bool tmb_ads_enabled_ = true;\n  bool tmb_tracking_enabled_ = true;\n  bool tmb_runtime_database_ = false;\n  std::string tmb_cosmetic_css_;\n  std::string tmb_procedural_rules_;\n  std::string tmb_csp_;/'
elif grep -Fq 'void SetTmbShields(bool block_ads, bool runtime_database, const std::string& cosmetic_css) override;' "$renderer_h"; then
  edit "$renderer_h" -e 's/  void SetTmbShields(bool block_ads, bool runtime_database, const std::string& cosmetic_css) override;/  void SetTmbShields(bool block_ads, bool block_tracking, bool runtime_database, const std::string\& cosmetic_css, const std::string\& procedural_rules, const std::string\& csp_header) override;/' \
    -e '/  bool tmb_ads_enabled_ = true;/a\  bool tmb_tracking_enabled_ = true;' \
    -e '/  std::string tmb_cosmetic_css_;/a\  std::string tmb_procedural_rules_;\n  std::string tmb_csp_;'
elif grep -Fq 'void SetTmbShields(bool block_ads, bool runtime_database, const std::string& cosmetic_css, const std::string& procedural_rules) override;' "$renderer_h"; then
  edit "$renderer_h" -e 's/  void SetTmbShields(bool block_ads, bool runtime_database, const std::string& cosmetic_css, const std::string& procedural_rules) override;/  void SetTmbShields(bool block_ads, bool block_tracking, bool runtime_database, const std::string\& cosmetic_css, const std::string\& procedural_rules, const std::string\& csp_header) override;/' \
    -e '/  bool tmb_ads_enabled_ = true;/a\  bool tmb_tracking_enabled_ = true;' \
    -e '/  std::string tmb_procedural_rules_;/a\  std::string tmb_csp_;'
elif grep -Fq 'void SetTmbShields(bool block_ads, bool runtime_database, const std::string& cosmetic_css, const std::string& procedural_rules, const std::string& csp_header) override;' "$renderer_h"; then
  edit "$renderer_h" -e 's/  void SetTmbShields(bool block_ads, bool runtime_database, const std::string& cosmetic_css, const std::string& procedural_rules, const std::string& csp_header) override;/  void SetTmbShields(bool block_ads, bool block_tracking, bool runtime_database, const std::string\& cosmetic_css, const std::string\& procedural_rules, const std::string\& csp_header) override;/' \
    -e '/  bool tmb_ads_enabled_ = true;/a\  bool tmb_tracking_enabled_ = true;'
elif ! grep -Fq 'void SetTmbShields(bool block_ads, bool block_tracking, bool runtime_database, const std::string& cosmetic_css, const std::string& procedural_rules, const std::string& csp_header) override;' "$renderer_h"; then
  edit "$renderer_h" -e '/  \/\/ chrome::mojom::ChromeRenderFrame:/a\  void SetTmbShields(bool block_ads, bool block_tracking, bool runtime_database, const std::string\& cosmetic_css, const std::string\& procedural_rules, const std::string\& csp_header) override;\n  bool tmb_ads_enabled_ = true;\n  bool tmb_tracking_enabled_ = true;\n  bool tmb_runtime_database_ = false;\n  std::string tmb_cosmetic_css_;\n  std::string tmb_procedural_rules_;\n  std::string tmb_csp_;'
fi
if ! grep -Fq 'bool tmb_tracking_enabled_ = true;' "$renderer_h"; then
  edit "$renderer_h" -e '/  bool tmb_ads_enabled_ = true;/a\  bool tmb_tracking_enabled_ = true;'
fi
if ! grep -Fq 'std::string tmb_procedural_rules_;' "$renderer_h"; then
  edit "$renderer_h" -e '/  std::string tmb_cosmetic_css_;/a\  std::string tmb_procedural_rules_;'
fi
if ! grep -Fq 'std::string tmb_csp_;' "$renderer_h"; then
  edit "$renderer_h" -e '/  std::string tmb_procedural_rules_;/a\  std::string tmb_csp_;'
fi
renderer="$src/chrome/renderer/chrome_render_frame_observer.cc"
include "$renderer" 'chrome/renderer/tmb_content_filter.h'
include "$renderer" 'base/strings/utf_string_conversions.h'
include "$renderer" 'third_party/blink/public/web/web_document.h'
include "$renderer_h" 'content/public/renderer/render_frame_observer_tracker.h'
if ! grep -Fq 'RenderFrameObserverTracker<ChromeRenderFrameObserver>' "$renderer_h"; then
  edit "$renderer_h" -e '/^                                  public chrome::mojom::ChromeRenderFrame {/i\                                  public content::RenderFrameObserverTracker<ChromeRenderFrameObserver>,'
  edit "$renderer" -e '/    : content::RenderFrameObserver(render_frame),/a\      content::RenderFrameObserverTracker<ChromeRenderFrameObserver>(render_frame),'
fi
if ! grep -Fq 'void RunTmbDocumentStart();' "$renderer_h"; then
  edit "$renderer_h" -e '/  ~ChromeRenderFrameObserver() override;/a\  void RunTmbDocumentStart();'
fi
cat > "$work/renderer" <<'CPP'
void ChromeRenderFrameObserver::SetTmbShields(
    bool block_ads, bool block_tracking, bool runtime_database,
    const std::string& cosmetic_css, const std::string& procedural_rules,
    const std::string& csp_header) {
  tmb_ads_enabled_ = block_ads;
  tmb_tracking_enabled_ = block_tracking;
  tmb_runtime_database_ = runtime_database;
  tmb_cosmetic_css_ = cosmetic_css;
  tmb_procedural_rules_ = procedural_rules;
  tmb_csp_ = csp_header;
}

void ChromeRenderFrameObserver::DidCreateDocumentElement() {
  if (!tmb_ads_enabled_ && !tmb_tracking_enabled_) return;
  auto document = render_frame()->GetWebFrame()->GetDocument();
  const GURL url = document.Url();
  if (!url.SchemeIsHTTPOrHTTPS()) return;
  const std::string css = tmb_runtime_database_
      ? tmb_cosmetic_css_
      : tmb::content_filter::BuildCSS(url.host(), tmb_ads_enabled_,
                                      tmb_tracking_enabled_);
  if (!css.empty()) {
    document.InsertStyleSheet(blink::WebString::FromUtf8(css), nullptr,
                              blink::WebCssOrigin::kUser);
  }
}

void ChromeRenderFrameObserver::RunTmbDocumentStart() {
  if (!tmb_ads_enabled_ && !tmb_tracking_enabled_) return;
  const GURL url = render_frame()->GetWebFrame()->GetDocument().Url();
  if (!url.SchemeIsHTTPOrHTTPS()) return;
  const std::string rules = tmb_runtime_database_
      ? tmb_procedural_rules_
      : tmb::content_filter::BuildProceduralRules(
            url.host(), tmb_ads_enabled_, tmb_tracking_enabled_);
  if (!rules.empty()) {
    render_frame()->ExecuteJavaScript(base::UTF8ToUTF16(
        tmb::content_filter::BuildProceduralScript(rules)));
  }
  if (!tmb_csp_.empty()) {
    std::string escaped;
    escaped.reserve(tmb_csp_.size() + 16);
    for (char c : tmb_csp_) {
      if (c == '\\' || c == '"') {
        escaped.push_back('\\');
        escaped.push_back(c);
      } else if (c == '\n') {
        escaped.append("\\n");
      } else if (c == '\r') {
      } else {
        escaped.push_back(c);
      }
    }
    const std::string script =
        "(function(){var d=document;var c=\"" + escaped +
        "\";if(!c)return;c.split('\\n').forEach(function(v){if(!v)return;"
        "var m=d.createElement('meta');m.httpEquiv='Content-Security-Policy';"
        "m.content=v;(d.head||d.documentElement).appendChild(m);});})();";
    render_frame()->ExecuteJavaScript(base::UTF8ToUTF16(script));
  }
}

CPP
# Replace our complete block as it evolves; document-element notification
# forbids script execution, so JavaScript runs in Chromium's document-start hook.
awk -v body="$work/renderer" '
  /^void ChromeRenderFrameObserver::SetTmbShields\(/ {skip=1;next}
  /^void ChromeRenderFrameObserver::DidCreateNewDocument\(\)/ {
    while((getline line<body)>0)print line;close(body);skip=0
  }
  !skip {print}
' "$renderer" > "$work/edit"
copy_changed "$work/edit" "$renderer"
client="$src/chrome/renderer/chrome_content_renderer_client.cc"
if ! grep -Fq 'observer->RunTmbDocumentStart();' "$client"; then
  edit "$client" -e '/^void ChromeContentRendererClient::RunScriptsAtDocumentStart(/,+1 { /content::RenderFrame\* render_frame) {/a\  if (auto* observer = ChromeRenderFrameObserver::Get(render_frame))\n    observer->RunTmbDocumentStart();
  }'
fi
edit "$renderer" -e 's/blink::WebString::FromUTF8(css)/blink::WebString::FromUtf8(css)/'
renderer_gn="$src/chrome/renderer/BUILD.gn"
if ! grep -Fq '"tmb_content_filter.h",' "$renderer_gn"; then
  edit "$renderer_gn" -e '/    "chrome_render_frame_observer.cc",/a\    "tmb_content_filter.h",'
fi

copy_changed "$root/scripts/tmb_shields_tab_helper.h" "$src/chrome/browser/tmb_shields_tab_helper.h"
copy_changed "$root/scripts/tmb_shields_tab_helper.cc" "$src/chrome/browser/tmb_shields_tab_helper.cc"
features="$src/chrome/browser/ui/tabs/tab_features.cc"
include "$features" 'chrome/browser/tmb_shields_tab_helper.h'
if ! grep -Fq 'TmbShieldsTabHelper::CreateForWebContents(tab.GetContents());' "$features"; then
  edit "$features" -e '/^void TabFeatures::Init(TabInterface& tab, Profile\* profile) {$/a\  TmbShieldsTabHelper::CreateForWebContents(tab.GetContents());'
fi
ui_gn="$src/chrome/browser/ui/tabs/BUILD.gn"
if ! grep -Fq '"../../tmb_shields_tab_helper.h",' "$ui_gn"; then
  edit "$ui_gn" -e '/      "tab_features.cc",/a\      "../../tmb_shields_tab_helper.h",'
fi
if ! grep -Fq '"../../tmb_shields_tab_helper.cc",' "$ui_gn"; then
  edit "$ui_gn" -e '/      "tab_features.cc",/a\      "../../tmb_shields_tab_helper.cc",'
fi
toolbar="$src/chrome/browser/ui/views/toolbar/toolbar_view.cc"
if ! grep -Fq 'TMB reloads after changing Shields so content hooks follow the switch.' "$toolbar"; then
  edit "$toolbar" -e '/    } else if (command_id == 4) {$/,/^  }$/c\    } else if (command_id == 4) {\n      chrome::ExecuteCommand(browser_, IDC_RELOAD);\n    }\n    // TMB reloads after changing Shields so content hooks follow the switch.\n    if (command_id >= 1 \&\& command_id <= 3)\n      chrome::ExecuteCommand(browser_, IDC_RELOAD);\n  }'
fi

# A compile-only harness option permits isolated headless regression tests.
# The normal build does not enable it and still ignores launch arguments.
chrome_gn="$src/chrome/BUILD.gn"
if ! grep -Fq 'tmb_browser_fixture = false' "$chrome_gn"; then
  edit "$chrome_gn" -e '/^declare_args() {$/a\  tmb_browser_fixture = false'
fi
if ! grep -Fq 'defines += [ "TMB_BROWSER_FIXTURE" ]' "$chrome_gn"; then
  edit "$chrome_gn" -e '/^    defines = \[\]$/a\    if (tmb_browser_fixture) {\n      defines += [ "TMB_BROWSER_FIXTURE" ]\n    }'
fi
main="$src/chrome/app/chrome_main.cc"
if ! grep -Fq '#if !defined(TMB_BROWSER_FIXTURE)' "$main"; then
  awk '
    /\/\/ TMB ignores browser-process command-line arguments\./ {
      print; print "#if !defined(TMB_BROWSER_FIXTURE)"; inside=1; next
    }
    inside && /^#endif  \/\/ BUILDFLAG\(IS_LINUX\)/ {
      print "#endif  // !defined(TMB_BROWSER_FIXTURE)"; inside=0
    }
    {print}
  ' "$main" > "$work/edit"
  copy_changed "$work/edit" "$main"
fi
printf 'TMB native cosmetic filtering and YouTube data adapter installed; Shields state reaches renderers.\n'
