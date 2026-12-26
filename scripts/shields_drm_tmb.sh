#!/usr/bin/env bash
# Local ad/tracker Shields with profile preferences, blank NTP and About cleanup.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB SHIELDS DRM' "$0" "$@"
fi
src="$1"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
sed_changed() {
  local file="$1"; shift
  local expression
  local -a expressions=()
  for expression in "$@"; do expressions+=(-e "$expression"); done
  sed "${expressions[@]}" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
rewrite() {
  local file="$1" anchor="$2" marker="$3" body="$4"
  grep -Fq "$marker" "$file" && return 0
  awk -v anchor="$anchor" -v body="$body" '
    !done && !skip && index($0,anchor) {
      while((getline line<body)>0) print line;
      close(body); skip=1; next;
    }
    skip && $0=="}" {skip=0; done=1; next}
    skip {next}
    {print}
    END {if(!done || skip) exit 3}
  ' "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
root="$(cd "$(dirname "$0")/.." && pwd)"
insert_before() {
  local file="$1" anchor="$2" marker="$3" body="$4"
  grep -Fq "$marker" "$file" && return 0
  awk -v anchor="$anchor" -v body="$body" '
    !done && index($0,anchor) {
      while((getline line<body)>0) print line;
      close(body); done=1;
    }
    {print}
    END {if(!done) exit 3}
  ' "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
insert_after() {
  local file="$1" anchor="$2" marker="$3" body="$4"
  grep -Fq "$marker" "$file" && return 0
  awk -v anchor="$anchor" -v body="$body" '
    {print}
    !done && index($0,anchor) {
      while((getline line<body)>0) print line;
      close(body); done=1;
    }
    END {if(!done) exit 3}
  ' "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
include() {
  local file="$1" header="$2"
  grep -Fq "#include \"$header\"" "$file" && return 0
  sed_changed "$file" "0,/#include /s@#include @#include \"$header\"\n#include @"
}
# Remove the About paragraph, retaining bundled licenses and copyright files.
sed_changed "$src/chrome/browser/resources/settings/about_page/about_page.html.ts" \
  '/    <div class="info-section">/{N; /aboutProductLicense/{N;d;};P;D;}'
copy_changed "$root/assets/tmb/blank_new_tab.html" "$src/chrome/browser/resources/new_tab_page/new_tab_page.html"
copy_changed "$root/assets/tmb/new_tab.html" "$src/chrome/browser/resources/new_tab_page_third_party/new_tab_page_third_party.html"
mixers="$src/chrome/browser/ui/color/chrome_color_mixers.cc"
if ! grep -Fq 'TMB blank new-tab page has a single uniform surface.' "$mixers"; then
  sed_changed "$mixers" '/  tmb\[kColorToolbar\] =/a\  // TMB blank new-tab page has a single uniform surface.\n  tmb[kColorNewTabPageBackground] = {SkColorSetRGB(0x18, 0x19, 0x1C)};\n  tmb[kColorNewTabPageBackgroundOverride] = {SkColorSetRGB(0x18, 0x19, 0x1C)};'
fi
# Compile host-anchored network rules into native TMB tables before Chromium
# builds. This uses TMB's local filter data, not another browser extension.
cat > "$work/filter" <<'CPP'
// TMB's independently implemented matcher for local filter-list data.
#ifndef NET_URL_REQUEST_TMB_PRIVACY_FILTER_H_
#define NET_URL_REQUEST_TMB_PRIVACY_FILTER_H_
#include <algorithm>
#include <cctype>
#include <cstdint>
#include <deque>
#include <iterator>
#include <memory>
#include <set>
#include <span>
#include <string>
#include <string_view>
#include <vector>
#include "net/url_request/tmb_request_metadata.h"
#include "url/gurl.h"
namespace net::tmb {
inline constexpr uint32_t kAllRequestTypes = 8191u;
enum RuleFlag : uint32_t {
  kThirdPartyOnly = 2u, kFirstPartyOnly = 4u, kRequireSubdomain = 8u,
  kMatchCase = 16u, kImportant = 32u, kRegexPattern = 64u,
  kHostPattern = 128u
};
struct Rule {
  std::string_view host;
  std::string_view path_pattern;
  std::string_view domains;
  uint32_t type_mask;
  uint32_t flags;
  std::string_view directive;
};
CPP
for spec in ads:easylist tracking:easyprivacy; do
  IFS=: read -r group list <<< "$spec"
  for kind in block exceptions csp_block csp_exceptions; do
    : > "$work/$group"_"$kind"
  done
  TMB_RULE_OUTPUT_DIR="$work" awk -v rule_group="$group" \
    -f "$root/scripts/compile_shields_rules_tmb.awk" \
    "$root/assets/tmb/blocklists/$list.txt"
  for kind in csp_block csp_exceptions; do
    name="$(printf '%s' "$group" | sed 's/^[a-z]/\U&/')"
    if [[ "$kind" == "csp_exceptions" ]]; then suffix="CspExceptions"; else suffix="CspBlock"; fi
    printf 'inline const Rule k%s%sRules[] = {\n  {"", "", "", kAllRequestTypes, 0u, ""},\n' \
        "$name" "$suffix" >> "$work/filter"
    LC_ALL=C sort -u "$work/$group"_"$kind" | awk -F '\t' '
      function quote(s, out, i, c) {
        out = "std::string_view(\""
        for (i = 1; i <= length(s); i++) {
          c = substr(s, i, 1)
          if (c == "\\") out = out "\\\\"
          else if (c == "\"") out = out "\\\""
          else if (c == "\t") out = out "\\t"
          else out = out c
        }
        return out "\", " length(s) ")"
      }
      NF >= 5 {
        directive = (NF >= 6 ? $6 : "")
        printf "  {%s, %s, %s, %su, %su, %s},\n",
            quote($1), quote($2), quote($3), $4, $5, quote(directive)
      }
    ' >> "$work/filter"
    printf '};\n' >> "$work/filter"
  done
  for kind in block exceptions; do
    name="$(printf '%s' "$group" | sed 's/^[a-z]/\U&/')"
    if [[ "$kind" == "exceptions" ]]; then suffix="Exceptions"; else suffix="Block"; fi
    printf 'inline const Rule k%s%sRules[] = {\n  {"", "", "", kAllRequestTypes, 0u, ""},\n' \
        "$name" "$suffix" >> "$work/filter"
    LC_ALL=C sort -u "$work/$group"_"$kind" | awk -F '\t' 'BEGIN { OFS = "\t" } {
      rank = ($1 == "" ? 0 : (int($5 / 128) % 2 ? 1 : 2));
      print rank, $0
    }' | LC_ALL=C sort -t $'\t' -k1,1n -k2,2 | cut -f2- | awk -F '\t' '
      function quote(s, out, i, c) {
        out = "std::string_view(\""
        for (i = 1; i <= length(s); i++) {
          c = substr(s, i, 1)
          if (c == "\\") out = out "\\\\"
          else if (c == "\"") out = out "\\\""
          else if (c == "\t") out = out "\\t"
          else out = out c
        }
        return out "\", " length(s) ")"
      }
      NF == 5 {
        printf "  {%s, %s, %s, %su, %su},\n",
            quote($1), quote($2), quote($3), $4, $5
      }
    ' >> "$work/filter"
    printf '};\n' >> "$work/filter"
  done
done
cat "$root/scripts/tmb_filter_runtime_tmb.h" >> "$work/filter"
copy_changed "$work/filter" "$src/net/url_request/tmb_privacy_filter.h"
context="$src/net/url_request/url_request_context.h"
cat > "$work/context_public" <<'CPP'
  // TMB Shields is per network context, including isolated/incognito partitions.
  bool tmb_ads_enabled() const { return tmb_ads_enabled_; }
  bool tmb_tracking_enabled() const { return tmb_tracking_enabled_; }
  void SetTmbShields(bool ads, bool tracking) {
    tmb_ads_enabled_ = ads;
    tmb_tracking_enabled_ = tracking;
  }
CPP
insert_before "$context" '  NetLog* net_log() const {' 'TMB Shields is per network context' "$work/context_public"
cat > "$work/context_private" <<'CPP'
  bool tmb_ads_enabled_ = true;
  bool tmb_tracking_enabled_ = true;
CPP
insert_before "$context" '  THREAD_CHECKER(thread_checker_);' 'bool tmb_ads_enabled_ = true;' "$work/context_private"
factory="$src/net/url_request/url_request_job_factory.cc"
include "$factory" 'net/url_request/url_request_context.h'
include "$factory" 'net/http/http_request_headers.h'
cat > "$work/request_classifier" <<'CPP'
std::string_view TmbInitiatorHost(const URLRequest& request) {
  if (!request.initiator().has_value()) return {};
  return request.initiator()->host();
}

net::tmb::RequestType TmbRequestType(const URLRequest& request) {
  if (request.is_for_websockets()) return net::tmb::RequestType::kWebSocket;
  const auto destination =
      request.extra_request_headers().GetHeader("Sec-Fetch-Dest");
  if (!destination) return net::tmb::RequestType::kUnknown;
  if (*destination == "document") return net::tmb::RequestType::kDocument;
  if (*destination == "iframe" || *destination == "frame")
    return net::tmb::RequestType::kSubdocument;
  if (*destination == "script" || *destination == "worker" ||
      *destination == "sharedworker" || *destination == "serviceworker")
    return net::tmb::RequestType::kScript;
  if (*destination == "image") return net::tmb::RequestType::kImage;
  if (*destination == "style") return net::tmb::RequestType::kStylesheet;
  if (*destination == "font") return net::tmb::RequestType::kFont;
  if (*destination == "object" || *destination == "embed")
    return net::tmb::RequestType::kObject;
  if (*destination == "audio" || *destination == "video" ||
      *destination == "track")
    return net::tmb::RequestType::kMedia;
  if (*destination == "empty") {
    const auto mode =
        request.extra_request_headers().GetHeader("Sec-Fetch-Mode");
    if (mode && (*mode == "cors" || *mode == "same-origin"))
      return net::tmb::RequestType::kXmlHttpRequest;
  }
  return net::tmb::RequestType::kUnknown;
}

CPP
insert_before "$factory" '// TODO(mmenke): Look into removing this class' \
  'std::string_view TmbInitiatorHost(' "$work/request_classifier"
sed_changed "$factory" \
  '/^          TmbRequestType(\*request),$/{N;s/          TmbRequestType(\*request),\n          TmbRequestType(\*request),/          TmbRequestType(*request),/;}'
if ! grep -Fq 'TmbRequestType(*request)' "$factory"; then
  sed_changed "$factory" \
    's/net::tmb::ShouldBlock(request->url().host(),/net::tmb::ShouldBlock(request->url(),\n          TmbInitiatorHost(*request),/' \
    's/!request->site_for_cookies().IsFirstParty(request->url())))/!request->site_for_cookies().IsFirstParty(request->url()),\n          TmbRequestType(*request)))/'
fi
if ! grep -Fq 'TmbInitiatorHost(*request)' "$factory" || ! grep -Fq 'TmbRequestType(*request)' "$factory"; then
  echo 'error: failed to extend TMB privacy filter call' >&2
  exit 1
fi
# Propagate preferences through Mojo to the sandboxed network service.
mojom="$src/services/network/public/mojom/network_context.mojom"
if ! grep -Fq 'bool tmb_block_ads = true;' "$mojom"; then
  sed_changed "$mojom" '/  bool enable_referrers = true;/a\  // TMB local Shields switches, initialized for every profile partition.\n  bool tmb_block_ads = true;\n  bool tmb_block_tracking = true;'
fi
if ! grep -Fq 'SetTmbShields(bool block_ads, bool block_tracking);' "$mojom"; then
  sed_changed "$mojom" '/  SetEnableReferrers(bool enable_referrers);/a\  SetTmbShields(bool block_ads, bool block_tracking);'
fi
network_h="$src/services/network/network_context.h"
if ! grep -Fq 'void SetTmbShields(bool block_ads, bool block_tracking) override;' "$network_h"; then
  sed_changed "$network_h" '/  void SetEnableReferrers(bool enable_referrers) override;/a\  void SetTmbShields(bool block_ads, bool block_tracking) override;'
fi
network="$src/services/network/network_context.cc"
cat > "$work/set_shields" <<'CPP'
void NetworkContext::SetTmbShields(bool block_ads, bool block_tracking) {
  // TMB changes apply immediately to subsequent requests, without restart.
  url_request_context_->SetTmbShields(block_ads, block_tracking);
}

CPP
insert_before "$network" 'void NetworkContext::SetEnableReferrers(bool enable_referrers) {' 'void NetworkContext::SetTmbShields(' "$work/set_shields"
if ! grep -Fq 'params_->tmb_block_ads, params_->tmb_block_tracking' "$network"; then
  sed_changed "$network" '/  url_request_context_ = url_request_context_owner_.url_request_context.get();/a\  url_request_context_->SetTmbShields(\n      params_->tmb_block_ads, params_->tmb_block_tracking);'
fi
profile="$src/chrome/browser/net/profile_network_context_service.cc"
profile_h="$src/chrome/browser/net/profile_network_context_service.h"
if ! grep -Fq 'void UpdateTmbShields();' "$profile_h"; then
  sed_changed "$profile_h" '/  void UpdateReferrersEnabled();/a\  void UpdateTmbShields();'
fi
if ! grep -Fq 'registry->RegisterBooleanPref("tmb.shields.adblock", true);' "$profile"; then
  sed_changed "$profile" '/    user_prefs::PrefRegistrySyncable\* registry) {/a\  registry->RegisterBooleanPref("tmb.shields.adblock", true);\n  registry->RegisterBooleanPref("tmb.shields.tracking", true);'
fi
if ! grep -Fq 'TMB observes both persisted Shields switches.' "$profile"; then
  sed_changed "$profile" '/  pref_change_registrar_.Init(profile_prefs);/a\  // TMB observes both persisted Shields switches.\n  auto tmb_update = base::BindRepeating(\n      &ProfileNetworkContextService::UpdateTmbShields, base::Unretained(this));\n  pref_change_registrar_.Add("tmb.shields.adblock", tmb_update);\n  pref_change_registrar_.Add("tmb.shields.tracking", tmb_update);'
fi
cat > "$work/profile_update" <<'CPP'
void ProfileNetworkContextService::UpdateTmbShields() {
  const bool ads = profile_->GetPrefs()->GetBoolean("tmb.shields.adblock");
  const bool tracking = profile_->GetPrefs()->GetBoolean("tmb.shields.tracking");
  profile_->ForEachLoadedStoragePartition(
      [ads, tracking](content::StoragePartition* partition) {
        partition->GetNetworkContext()->SetTmbShields(ads, tracking);
      });
}

CPP
insert_before "$profile" 'void ProfileNetworkContextService::UpdateAcceptLanguage() {' 'void ProfileNetworkContextService::UpdateTmbShields()' "$work/profile_update"
if ! grep -Fq 'network_context_params->tmb_block_ads =' "$profile"; then
  sed_changed "$profile" '/  network_context_params->enable_referrers = enable_referrers_.GetValue();/a\  network_context_params->tmb_block_ads =\n      profile_->GetPrefs()->GetBoolean("tmb.shields.adblock");\n  network_context_params->tmb_block_tracking =\n      profile_->GetPrefs()->GetBoolean("tmb.shields.tracking");'
fi
# A native toolbar button: independent checkboxes, master switch, explicit reload.
toolbar="$src/chrome/browser/ui/views/toolbar/toolbar_view.cc"
sed_changed "$toolbar" '/simple_menu_model.h/d'
sed_changed "$toolbar" '/chrome\/browser\/ui\/tabs\/public\/tab_interface.h/d'
for header in base/strings/string_number_conversions.h base/strings/utf_string_conversions.h \
    base/location.h base/memory/weak_ptr.h \
    base/task/single_thread_task_runner.h \
    chrome/browser/tmb_shields_tab_helper.h \
    components/tabs/public/tab_interface.h \
    components/prefs/pref_change_registrar.h components/vector_icons/vector_icons.h \
    content/public/browser/web_contents.h \
    chrome/browser/ui/browser_commands.h chrome/browser/ui/color/chrome_color_id.h \
    ui/views/background.h ui/views/border.h \
    ui/views/bubble/bubble_border.h ui/views/bubble/bubble_dialog_delegate_view.h \
    ui/base/mojom/dialog_button.mojom.h ui/color/color_id.h \
    ui/views/controls/button/md_text_button.h \
    ui/views/controls/button/toggle_button.h ui/views/controls/label.h \
    ui/views/layout/box_layout_view.h ui/views/layout/flex_layout.h \
    ui/views/widget/widget.h \
    ui/views/style/typography.h; do include "$toolbar" "$header"; done
cat > "$work/shields_button" <<'CPP'
// TMB Shields has no extension, service or telemetry; list updates run only from Settings.
class TmbShieldsBubble final : public views::BubbleDialogDelegate {
 public:
  TmbShieldsBubble(views::View* anchor,
                   BrowserWindowInterface* browser,
                   Profile* profile)
      : BubbleDialogDelegate(anchor, views::BubbleBorder::TOP_RIGHT),
        browser_(browser),
        profile_(profile) {
    SetButtons(static_cast<int>(ui::mojom::DialogButton::kNone));
    SetShowCloseButton(true);
    SetTitle(u"TMOS Shields");
    set_fixed_width(380);
    set_close_on_deactivate(true);

    auto view_contents = std::make_unique<views::BoxLayoutView>();
    content_ = view_contents.get();
    SetContentsView(std::move(view_contents));
    content_->SetOrientation(views::BoxLayout::Orientation::kVertical);
    content_->SetCrossAxisAlignment(
        views::BoxLayout::CrossAxisAlignment::kStretch);
    content_->SetInsideBorderInsets(gfx::Insets(18));
    content_->SetBetweenChildSpacing(12);

    const SkColor card = SkColorSetRGB(0x20, 0x21, 0x26);
    const SkColor border = SkColorSetRGB(0x58, 0x59, 0x62);
    const SkColor text = SkColorSetRGB(0xE9, 0xE9, 0xEE);
    const SkColor muted = SkColorSetRGB(0xC8, 0xC8, 0xCE);
    const SkColor orange = SkColorSetRGB(0xFF, 0x78, 0x18);

    const bool ads = profile_->GetPrefs()->GetBoolean("tmb.shields.adblock");
    const bool tracking =
        profile_->GetPrefs()->GetBoolean("tmb.shields.tracking");
    const bool active = ads || tracking;

    auto* hero = content_->AddChildView(
        std::make_unique<views::BoxLayoutView>());
    hero->SetOrientation(views::BoxLayout::Orientation::kVertical);
    hero->SetCrossAxisAlignment(views::BoxLayout::CrossAxisAlignment::kStretch);
    hero->SetInsideBorderInsets(gfx::Insets(16));
    hero->SetBetweenChildSpacing(6);
    hero->SetBackground(views::CreateRoundedRectBackground(card, 0, 1));
    hero->SetBorder(views::CreateRoundedRectBorder(1, 0, border));

    auto* site = hero->AddChildView(std::make_unique<views::Label>(
        CurrentHost(), views::style::CONTEXT_LABEL,
        views::style::STYLE_BODY_2_MEDIUM));
    site->SetHorizontalAlignment(gfx::ALIGN_LEFT);
    site->SetEnabledColor(text);

    auto* status = hero->AddChildView(std::make_unique<views::Label>(
        active ? u"Protection is on" : u"Protection is paused",
        views::style::CONTEXT_LABEL, views::style::STYLE_BODY_2_MEDIUM));
    status->SetHorizontalAlignment(gfx::ALIGN_LEFT);
    status->SetEnabledColor(active ? orange : muted);

    auto* count_row = hero->AddChildView(
        std::make_unique<views::BoxLayoutView>());
    count_row->SetOrientation(views::BoxLayout::Orientation::kHorizontal);
    count_row->SetCrossAxisAlignment(
        views::BoxLayout::CrossAxisAlignment::kCenter);
    count_row->SetBetweenChildSpacing(8);

    content::WebContents* contents = GetActiveContents();
    const auto* helper = contents
        ? TmbShieldsTabHelper::FromWebContents(contents)
        : nullptr;
    const std::uint32_t blocked =
        helper ? helper->blocked_request_count() : 0;
    auto* count = count_row->AddChildView(std::make_unique<views::Label>(
        base::NumberToString16(blocked), views::style::CONTEXT_LABEL,
        views::style::STYLE_HEADLINE_2));
    count->SetEnabledColor(orange);
    auto* count_label = count_row->AddChildView(
        std::make_unique<views::Label>(
            u"ads & trackers blocked", views::style::CONTEXT_LABEL,
            views::style::STYLE_BODY_2_MEDIUM));
    count_label->SetEnabledColor(muted);

    AddToggleRow(u"Block ads", u"Hide known advertising requests", ads,
        base::BindRepeating(&TmbShieldsBubble::ToggleAds,
                            base::Unretained(this)));
    AddToggleRow(u"Block trackers", u"Limit cross-site tracking requests",
        tracking, base::BindRepeating(&TmbShieldsBubble::ToggleTracking,
                                      base::Unretained(this)));

    auto* note = content_->AddChildView(std::make_unique<views::Label>(
        u"Changes reload this page to take effect",
        views::style::CONTEXT_LABEL, views::style::STYLE_SECONDARY));
    note->SetEnabledColor(muted);
    note->SetMultiLine(true);
  }

 private:
  content::WebContents* GetActiveContents() const {
    tabs::TabInterface* tab = browser_->GetActiveTabInterface();
    return tab ? tab->GetContents() : nullptr;
  }
  std::u16string CurrentHost() const {
    content::WebContents* contents = GetActiveContents();
    if (!contents) return u"No active page";
    const auto host = contents->GetLastCommittedURL().host();
    return host.empty() ? u"Current page" : base::UTF8ToUTF16(host);
  }
  void AddToggleRow(std::u16string title,
                    std::u16string description,
                    bool enabled,
                    views::Button::PressedCallback callback) {
    const SkColor card = SkColorSetRGB(0x20, 0x21, 0x26);
    const SkColor border = SkColorSetRGB(0x58, 0x59, 0x62);
    const SkColor text = SkColorSetRGB(0xE9, 0xE9, 0xEE);
    const SkColor muted = SkColorSetRGB(0xC8, 0xC8, 0xCE);

    auto row = std::make_unique<views::BoxLayoutView>();
    row->SetOrientation(views::BoxLayout::Orientation::kHorizontal);
    row->SetCrossAxisAlignment(views::BoxLayout::CrossAxisAlignment::kCenter);
    row->SetInsideBorderInsets(gfx::Insets::TLBR(12, 14, 12, 14));
    row->SetBetweenChildSpacing(12);
    row->SetBackground(views::CreateRoundedRectBackground(card, 0, 1));
    row->SetBorder(views::CreateRoundedRectBorder(1, 0, border));

    auto labels = std::make_unique<views::BoxLayoutView>();
    labels->SetOrientation(views::BoxLayout::Orientation::kVertical);
    labels->SetBetweenChildSpacing(2);
    auto* title_label = labels->AddChildView(std::make_unique<views::Label>(
        title, views::style::CONTEXT_LABEL, views::style::STYLE_BODY_2_MEDIUM));
    title_label->SetHorizontalAlignment(gfx::ALIGN_LEFT);
    title_label->SetEnabledColor(text);
    auto* description_label =
        labels->AddChildView(std::make_unique<views::Label>(
            description, views::style::CONTEXT_LABEL,
            views::style::STYLE_SECONDARY));
    description_label->SetHorizontalAlignment(gfx::ALIGN_LEFT);
    description_label->SetEnabledColor(muted);
    description_label->SetMultiLine(true);
    auto* labels_view = row->AddChildView(std::move(labels));
    row->SetFlexForView(labels_view, 1);

    auto* toggle = row->AddChildView(
        std::make_unique<views::ToggleButton>(std::move(callback)));
    toggle->SetIsOn(enabled);
    toggle->GetViewAccessibility().SetName(title);
    content_->AddChildView(std::move(row));
  }
  void TogglePreference(const char* pref_name) {
    auto* prefs = profile_->GetPrefs();
    prefs->SetBoolean(pref_name, !prefs->GetBoolean(pref_name));
    chrome::ExecuteCommand(browser_, IDC_RELOAD);
  }
  void ToggleAds() { TogglePreference("tmb.shields.adblock"); }
  void ToggleTracking() { TogglePreference("tmb.shields.tracking"); }

  raw_ptr<BrowserWindowInterface> browser_;
  raw_ptr<Profile> profile_;
  raw_ptr<views::BoxLayoutView> content_ = nullptr;
};

class TmbShieldsButton final : public ToolbarButton {
  METADATA_HEADER(TmbShieldsButton, ToolbarButton)
 public:
  explicit TmbShieldsButton(BrowserWindowInterface* browser)
      : ToolbarButton(PressedCallback()),
        browser_(browser),
        profile_(browser->GetProfile()->GetOriginalProfile()) {
    SetCallback(base::BindRepeating(&TmbShieldsButton::OpenBubble,
                                     base::Unretained(this)));
    registrar_.Init(profile_->GetPrefs());
    auto update = base::BindRepeating(&TmbShieldsButton::UpdateIcon,
                                       base::Unretained(this));
    registrar_.Add("tmb.shields.adblock", update);
    registrar_.Add("tmb.shields.tracking", update);
    SetVectorIcon(vector_icons::kShieldIcon);
    GetViewAccessibility().SetName(u"TMOS Shields");
  }
  ~TmbShieldsButton() override = default;

  void UpdateIcon() override {
    if (!GetColorProvider()) return;
    // Active Shields uses an opaque foreground, never an ink-drop overlay.
    const SkColor color = ShieldsEnabled()
        ? SkColorSetRGB(0xFF, 0x78, 0x18)
        : GetColorProvider()->GetColor(kColorToolbarButtonIcon);
    const SkColor hover_color = ShieldsEnabled()
        ? color : GetColorProvider()->GetColor(kColorToolbarButtonIconHovered);
    SetImageModel(STATE_NORMAL, ui::ImageModel::FromVectorIcon(
        vector_icons::kShieldIcon, color, 20));
    SetImageModel(STATE_HOVERED, ui::ImageModel::FromVectorIcon(
        vector_icons::kShieldIcon, hover_color, 20));
    SetImageModel(STATE_PRESSED, GetImageModel(STATE_HOVERED).value());
  }

 private:
  bool ShieldsEnabled() const {
    const auto* prefs = profile_->GetPrefs();
    return prefs->GetBoolean("tmb.shields.adblock") ||
           prefs->GetBoolean("tmb.shields.tracking");
  }
  void OpenBubble() {
    if (bubble_widget_) return;
    bubble_delegate_ = std::make_unique<TmbShieldsBubble>(
        this, browser_, profile_);
    bubble_widget_ = views::BubbleDialogDelegate::CreateBubble(
        bubble_delegate_.get(),
        base::BindOnce(&TmbShieldsButton::OnBubbleClosed,
                       weak_factory_.GetWeakPtr()));
    bubble_widget_->Show();
  }
  void OnBubbleClosed(views::Widget::ClosedReason) {
    auto* task_runner = base::SingleThreadTaskRunner::GetCurrentDefault().get();
    task_runner->DeleteSoon(FROM_HERE, std::move(bubble_widget_));
    task_runner->DeleteSoon(FROM_HERE, std::move(bubble_delegate_));
  }
  raw_ptr<BrowserWindowInterface> browser_;
  raw_ptr<Profile> profile_;
  PrefChangeRegistrar registrar_;
  std::unique_ptr<TmbShieldsBubble> bubble_delegate_;
  std::unique_ptr<views::Widget> bubble_widget_;
  base::WeakPtrFactory<TmbShieldsButton> weak_factory_{this};
};

CPP
if grep -Fq 'class TmbShieldsBubble final' "$toolbar"; then
  awk -v body="$work/shields_button" '
    /^class TmbShieldsBubble final/ {
      while ((getline line < body) > 0) print line;
      close(body); skip=1; next;
    }
    skip && /^BEGIN_METADATA\(TmbShieldsButton\)/ {
      skip=0; done=1; print; next;
    }
    skip { next }
    { print }
    END { if (!done || skip) exit 3 }
  ' "$toolbar" > "$work/edit"
  copy_changed "$work/edit" "$toolbar"
elif grep -Fq 'class TmbShieldsButton final' "$toolbar"; then
  awk -v body="$work/shields_button" '
    /^class TmbShieldsButton final/ {
      while ((getline line < body) > 0) print line;
      close(body); skip=1; next;
    }
    skip && /^BEGIN_METADATA\(TmbShieldsButton\)/ {
      skip=0; done=1; print; next;
    }
    skip { next }
    { print }
    END { if (!done || skip) exit 3 }
  ' "$toolbar" > "$work/edit"
  copy_changed "$work/edit" "$toolbar"
else
  insert_before "$toolbar" 'namespace {' 'class TmbShieldsButton final' "$work/shields_button"
fi
# Refresh the active icon on source trees that already contain the button.
cat > "$work/shields_icon" <<'CPP'
  void UpdateIcon() override {
    if (!GetColorProvider()) return;
    // Active Shields uses an opaque foreground, never an ink-drop overlay.
    const SkColor color = ShieldsEnabled()
        ? SkColorSetRGB(0xFF, 0x78, 0x18)
        : GetColorProvider()->GetColor(kColorToolbarButtonIcon);
    const SkColor hover_color = ShieldsEnabled()
        ? color : GetColorProvider()->GetColor(kColorToolbarButtonIconHovered);
    SetImageModel(STATE_NORMAL, ui::ImageModel::FromVectorIcon(
        vector_icons::kShieldIcon, color, 20));
    SetImageModel(STATE_HOVERED, ui::ImageModel::FromVectorIcon(
        vector_icons::kShieldIcon, hover_color, 20));
    SetImageModel(STATE_PRESSED, GetImageModel(STATE_HOVERED).value());
  }
CPP
awk -v body="$work/shields_icon" '
  /^class TmbShieldsButton final/ { shield=1 }
  shield && /^  void UpdateIcon\(\) override \{/ {
    while ((getline line < body) > 0) print line;
    close(body); skip=1; next;
  }
  skip && /^  }$/ { skip=0; next }
  skip { next }
  shield && /^};$/ { shield=0 }
  { print }
' "$toolbar" > "$work/edit"
copy_changed "$work/edit" "$toolbar"
awk '
  /^\/\/ TMB Shields has no extension, service, telemetry or remote filter updater\.$/ {
    if (seen++) next;
  }
  { print }
' "$toolbar" > "$work/edit"
copy_changed "$work/edit" "$toolbar"
if ! grep -Fq 'METADATA_HEADER(TmbShieldsButton, ToolbarButton)' "$toolbar"; then
  sed_changed "$toolbar" '/                               public ui::SimpleMenuModel::Delegate {/a\  METADATA_HEADER(TmbShieldsButton, ToolbarButton)'
fi
if ! grep -Fq 'BEGIN_METADATA(TmbShieldsButton)' "$toolbar"; then
  printf 'BEGIN_METADATA(TmbShieldsButton)\nEND_METADATA\n\n' > "$work/shields_metadata"
  insert_before "$toolbar" 'namespace {' 'BEGIN_METADATA(TmbShieldsButton)' "$work/shields_metadata"
fi
if ! grep -Fq 'AddChildView(std::make_unique<TmbShieldsButton>(browser_));' "$toolbar"; then
  sed_changed "$toolbar" '/    auto app_menu_button = std::make_unique<BrowserAppMenuButton>(this);/i\    AddChildView(std::make_unique<TmbShieldsButton>(browser_));'
fi
printf 'TMB blank NTP, About cleanup and local Shields toolbar controls applied.\n'
