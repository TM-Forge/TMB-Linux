#!/usr/bin/env bash
# Add TMB Settings -> Shields database with runtime EasyList/EasyPrivacy updates.
set -euo pipefail

if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
  source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
  tma_ui_optional 'TMB SHIELDS DATABASE UPDATE' "$0" "$@"
fi

src="${1:?usage: shields_database_update_tmb.sh chromium-src}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }

python3 - "$src" <<'PY'
import sys
from pathlib import Path

src = Path(sys.argv[1])

def read(rel):
    return (src / rel).read_text()

def write(rel, text):
    path = src / rel
    if path.read_text() != text:
        path.write_text(text)

def add_includes(text, includes):
    lines = text.splitlines(keepends=True)
    # Insert after the last unconditional top-level include so conditional
    # blocks such as #if BUILDFLAG(...) cannot hide the include.
    depth = 0
    top_include_at = None
    for i, existing in enumerate(lines):
        stripped = existing.strip()
        if stripped.startswith(('#if ', '#if\t', '#ifdef ', '#ifndef ')):
            depth += 1
        elif stripped.startswith('#endif'):
            depth = max(0, depth - 1)
        elif depth == 0 and (existing.startswith('#include "') or existing.startswith('#include <')):
            top_include_at = i + 1
    for include in includes:
        line = '#include "' + include + '"\n'
        if line in lines:
            continue
        insert_at = top_include_at
        if insert_at is None:
            for i, existing in enumerate(lines):
                if existing.startswith('#ifndef') or existing.startswith('#define'):
                    insert_at = i + 1
        if insert_at is None:
            insert_at = 0
        lines.insert(insert_at, line)
        top_include_at = insert_at + 1
    return ''.join(lines)

def replace_once(text, old, new, label):
    if old not in text:
        raise SystemExit(f'error: {label} anchor not found')
    return text.replace(old, new, 1)

def insert_before(text, anchor, block, label, marker=None):
    if marker and marker in text:
        return text
    if anchor not in text:
        raise SystemExit(f'error: {label} anchor not found')
    return text.replace(anchor, block + anchor, 1)

def insert_after(text, anchor, block, label, marker=None):
    if marker and marker in text:
        return text
    if anchor not in text:
        raise SystemExit(f'error: {label} anchor not found')
    return text.replace(anchor, anchor + block, 1)

# --- net/url_request/url_request_context.h ---------------------------------
rel = 'net/url_request/url_request_context.h'
text = read(rel)
if 'struct FilterData;' not in text:
    text = replace_once(text, 'namespace net {\n',
                        'namespace net {\nnamespace tmb {\nstruct FilterData;\n}\n', rel)
if 'SetTmbShieldsDatabase(' not in text:
    block = """  // TMB runtime Shields database shared by requests on this context.
  std::shared_ptr<const tmb::FilterData> tmb_filter_data() const {
    return tmb_filter_data_;
  }
  void SetTmbShieldsDatabase(const std::string& ads_list,
                             const std::string& tracking_list);

"""
    text = insert_before(text, '  NetLog* net_log() const { return net_log_; }\n',
                         block, rel)
if 'std::shared_ptr<const tmb::FilterData> tmb_filter_data_;' not in text:
    text = insert_before(text, '  THREAD_CHECKER(thread_checker_);\n',
                         '  std::shared_ptr<const tmb::FilterData> tmb_filter_data_;\n',
                         rel)
write(rel, text)

# --- net/url_request/url_request_context.cc --------------------------------
rel = 'net/url_request/url_request_context.cc'
text = read(rel)
if 'tmb_privacy_filter.h' not in text:
    text = add_includes(text, ['net/url_request/tmb_privacy_filter.h'])
if 'URLRequestContext::SetTmbShieldsDatabase' not in text:
    method = """void URLRequestContext::SetTmbShieldsDatabase(
    const std::string& ads_list, const std::string& tracking_list) {
  tmb_filter_data_ = tmb::ParseFilterData(ads_list, tracking_list);
}

"""
    idx = text.rfind('}  // namespace net')
    if idx < 0:
        raise SystemExit('error: url_request_context.cc namespace end missing')
    text = text[:idx] + method + text[idx:]
write(rel, text)

# --- net/url_request/url_request_job_factory.cc ----------------------------
rel = 'net/url_request/url_request_job_factory.cc'
text = read(rel)
call_start = text.find('net::tmb::ShouldBlock(')
if call_start < 0:
    raise SystemExit('error: TMB ShouldBlock call missing in url_request_job_factory.cc')
open_paren = text.index('(', call_start + len('net::tmb::ShouldBlock'))
depth = 0
end = None
for i in range(open_paren, len(text)):
    if text[i] == '(':
        depth += 1
    elif text[i] == ')':
        depth -= 1
        if depth == 0:
            end = i
            break
if end is None:
    raise SystemExit('error: unterminated TMB ShouldBlock call')
new_call = """net::tmb::ShouldBlock(request->url(),
          TmbInitiatorHost(*request),
          !request->site_for_cookies().IsFirstParty(request->url()),
          TmbRequestType(*request),
          request->context()->tmb_ads_enabled(),
          request->context()->tmb_tracking_enabled(),
          request->context()->tmb_filter_data().get())"""
text = text[:call_start] + new_call + text[end + 1:]
write(rel, text)

# --- services/network/public/mojom/network_context.mojom -------------------
rel = 'services/network/public/mojom/network_context.mojom'
text = read(rel)
if 'string tmb_ads_list;' not in text:
    anchor = '  bool tmb_block_tracking = true;\n'
    if anchor not in text:
        raise SystemExit('error: TMB network_context.mojom params anchor missing')
    text = insert_after(text, anchor,
        '  // TMB downloaded Shields lists; empty means use compiled defaults.\n'
        '  string tmb_ads_list;\n'
        '  string tmb_tracking_list;\n', rel)
if 'SetTmbShieldsDatabase(' not in text:
    anchor = '  SetTmbShields(bool block_ads, bool block_tracking);\n'
    if anchor not in text:
        raise SystemExit('error: TMB network_context.mojom SetTmbShields anchor missing')
    text = insert_after(text, anchor,
        '  // Replace runtime EasyList/EasyPrivacy data for subsequent requests.\n'
        '  SetTmbShieldsDatabase(string ads_list, string tracking_list);\n', rel)
write(rel, text)

# --- services/network/network_context.h ------------------------------------
rel = 'services/network/network_context.h'
text = read(rel)
if 'void SetTmbShieldsDatabase(' not in text:
    anchor = '  void SetTmbShields(bool block_ads, bool block_tracking) override;\n'
    if anchor not in text:
        raise SystemExit('error: network_context.h SetTmbShields anchor missing')
    text = insert_after(text, anchor,
        '  void SetTmbShieldsDatabase(const std::string& ads_list,\n'
        '                             const std::string& tracking_list) override;\n', rel)
write(rel, text)

# --- services/network/network_context.cc -----------------------------------
rel = 'services/network/network_context.cc'
text = read(rel)
if 'NetworkContext::SetTmbShieldsDatabase' not in text:
    anchor = 'void NetworkContext::SetEnableReferrers(bool enable_referrers) {\n'
    if anchor not in text:
        raise SystemExit('error: network_context.cc SetEnableReferrers anchor missing')
    method = """void NetworkContext::SetTmbShieldsDatabase(
    const std::string& ads_list, const std::string& tracking_list) {
  // TMB runtime list updates apply to subsequent requests without restart.
  if (url_request_context_) {
    url_request_context_->SetTmbShieldsDatabase(ads_list, tracking_list);
  }
}

"""
    text = insert_before(text, anchor, method, rel)
anchor = '      params_->tmb_block_ads, params_->tmb_block_tracking);\n'
if 'params_->tmb_ads_list' not in text:
    if anchor not in text:
        raise SystemExit('error: network_context.cc TMB initial params anchor missing')
    text = insert_after(text, anchor,
        '  url_request_context_->SetTmbShieldsDatabase(params_->tmb_ads_list,\n'
        '                                              params_->tmb_tracking_list);\n', rel)
write(rel, text)

# --- chrome/browser/net/profile_network_context_service.h ------------------
rel = 'chrome/browser/net/profile_network_context_service.h'
text = read(rel)
text = text.replace(
    'std::string TmbCosmeticCSSForHost(std::string_view host);',
    'std::string TmbCosmeticCSSForHost(std::string_view host, bool block_ads, bool block_tracking);')
text = text.replace(
    'std::string TmbProceduralRulesForHost(std::string_view host);',
    'std::string TmbProceduralRulesForHost(std::string_view host, bool block_ads, bool block_tracking);')
text = text.replace(
    'std::string TmbCSPForURL(const GURL& url);',
    'std::string TmbCSPForURL(const GURL& url, bool block_ads, bool block_tracking);')
if 'struct FilterData;' not in text:
    text = replace_once(text,
        'class ProfileNetworkContextService\n',
        'namespace net::tmb {\nstruct FilterData;\n}\n\nclass ProfileNetworkContextService\n',
        rel)
if 'TmbCosmeticCSSForHost' not in text:
    anchor = '  void UpdateAdditionalCertificates();\n'
    if anchor not in text:
        raise SystemExit('error: profile_network_context_service.h public anchor missing')
    text = insert_after(text, anchor,
        '\n  bool TmbShieldsRuntimeDatabaseActive();\n'
        '  std::string TmbCosmeticCSSForHost(std::string_view host, bool block_ads, bool block_tracking);\n'
        '  std::string TmbProceduralRulesForHost(std::string_view host, bool block_ads, bool block_tracking);\n'
        '  std::string TmbCSPForURL(const GURL& url, bool block_ads, bool block_tracking);\n'
        '  void UpdateTmbShieldsDatabase();\n', rel)
if 'TmbProceduralRulesForHost' not in text:
    anchor_method = '  std::string TmbCosmeticCSSForHost(std::string_view host, bool block_ads, bool block_tracking);\n'
    if anchor_method not in text:
        raise SystemExit('error: profile_network_context_service.h cosmetic anchor missing')
    text = insert_after(text, anchor_method,
        '  std::string TmbProceduralRulesForHost(std::string_view host, bool block_ads, bool block_tracking);\n', rel)
if 'TmbCSPForURL' not in text:
    anchor_method = '  std::string TmbProceduralRulesForHost(std::string_view host, bool block_ads, bool block_tracking);\n'
    if anchor_method not in text:
        raise SystemExit('error: profile_network_context_service.h procedural anchor missing')
    text = insert_after(text, anchor_method,
        '  std::string TmbCSPForURL(const GURL& url, bool block_ads, bool block_tracking);\n', rel)
if 'class GURL;' not in text:
    text = replace_once(text,
        'class ProfileNetworkContextService\n',
        'class GURL;\n\nclass ProfileNetworkContextService\n',
        rel)
if 'EnsureTmbShieldsDatabaseLoaded' not in text:
    anchor = '  PrefChangeRegistrar pref_change_registrar_;\n'
    if anchor not in text:
        raise SystemExit('error: profile_network_context_service.h private anchor missing')
    text = insert_after(text, anchor,
        '  void EnsureTmbShieldsDatabaseLoaded();\n'
        '  std::string tmb_ads_list_;\n'
        '  std::string tmb_tracking_list_;\n'
        '  int tmb_database_revision_ = -1;\n'
        '  std::shared_ptr<const net::tmb::FilterData> tmb_filter_data_;\n', rel)
write(rel, text)

# --- chrome/browser/net/profile_network_context_service.cc -----------------
rel = 'chrome/browser/net/profile_network_context_service.cc'
text = read(rel)
old_css = """std::string ProfileNetworkContextService::TmbCosmeticCSSForHost(
    std::string_view host, bool block_ads, bool block_tracking) {
  EnsureTmbShieldsDatabaseLoaded();
  if (!tmb_filter_data_) return {};
  return net::tmb::BuildCosmeticCSS(*tmb_filter_data_, host, block_ads,
                                    block_tracking);
}"""
new_css = """std::string ProfileNetworkContextService::TmbCosmeticCSSForHost(
    std::string_view host, bool block_ads, bool block_tracking) {
  EnsureTmbShieldsDatabaseLoaded();
  if (!tmb_filter_data_) return {};
  return net::tmb::BuildCosmeticCSS(*tmb_filter_data_, host, block_ads,
                                    block_tracking);
}"""
if old_css in text:
    text = text.replace(old_css, new_css)
old_proc = """std::string ProfileNetworkContextService::TmbProceduralRulesForHost(
    std::string_view host) {
  EnsureTmbShieldsDatabaseLoaded();
  if (!tmb_filter_data_) return {};
  return net::tmb::BuildProceduralRules(*tmb_filter_data_, host);
}"""
new_proc = """std::string ProfileNetworkContextService::TmbProceduralRulesForHost(
    std::string_view host, bool block_ads, bool block_tracking) {
  EnsureTmbShieldsDatabaseLoaded();
  if (!tmb_filter_data_) return {};
  return net::tmb::BuildProceduralRules(*tmb_filter_data_, host, block_ads,
                                        block_tracking);
}"""
if old_proc in text:
    text = text.replace(old_proc, new_proc)
old_csp = """std::string ProfileNetworkContextService::TmbCSPForURL(
    const GURL& url) {
  EnsureTmbShieldsDatabaseLoaded();
  if (!tmb_filter_data_) return net::tmb::BuildCSP(url);
  return net::tmb::BuildCSP(url, tmb_filter_data_.get());
}"""
new_csp = """std::string ProfileNetworkContextService::TmbCSPForURL(
    const GURL& url, bool block_ads, bool block_tracking) {
  EnsureTmbShieldsDatabaseLoaded();
  if (!tmb_filter_data_)
    return net::tmb::BuildCSP(url, nullptr, block_ads, block_tracking);
  return net::tmb::BuildCSP(url, tmb_filter_data_.get(), block_ads,
                            block_tracking);
}"""
if old_csp in text:
    text = text.replace(old_csp, new_csp)
includes = [
    'base/files/file_util.h',
    'net/url_request/tmb_privacy_filter.h',
    'url/gurl.h',
]
text = add_includes(text, includes)
if 'TmbReadShieldsDatabaseFiles' not in text:
    helper = """namespace {

bool TmbReadShieldsDatabaseFiles(const base::FilePath& profile_path,
                                 std::string* ads, std::string* tracking) {
  ads->clear();
  tracking->clear();
  const base::FilePath dir = profile_path.AppendASCII("TmbShields");
  if (!base::ReadFileToString(dir.AppendASCII("easylist.txt"), ads) ||
      !base::ReadFileToString(dir.AppendASCII("easyprivacy.txt"), tracking)) {
    ads->clear();
    tracking->clear();
    return false;
  }
  if (ads->size() < 10000 || tracking->size() < 10000 ||
      ads->find("! Title: EasyList") == std::string::npos ||
      tracking->find("! Title: EasyPrivacy") == std::string::npos) {
    ads->clear();
    tracking->clear();
    return false;
  }
  return true;
}

}  // namespace

"""
    anchor = 'ProfileNetworkContextService::ProfileNetworkContextService(Profile* profile)\n'
    text = insert_before(text, anchor, helper, rel)
if 'registry->RegisterIntegerPref("tmb.shields.database_revision", 0);' not in text:
    anchor = '  registry->RegisterBooleanPref("tmb.shields.tracking", true);\n'
    if anchor not in text:
        raise SystemExit('error: profile prefs TMB anchor missing')
    text = insert_after(text, anchor,
        '  registry->RegisterIntegerPref("tmb.shields.database_revision", 0);\n', rel)
if 'tmb.shields.database_revision' not in text.split('pref_change_registrar_.Add',1)[-1]:
    anchor = '  pref_change_registrar_.Add("tmb.shields.tracking", tmb_update);\n'
    if anchor not in text:
        raise SystemExit('error: profile pref registrar TMB anchor missing')
    text = insert_after(text, anchor,
        '  // TMB observes runtime Shields database refreshes.\n'
        '  pref_change_registrar_.Add(\n'
        '      "tmb.shields.database_revision",\n'
        '      base::BindRepeating(\n'
        '          &ProfileNetworkContextService::UpdateTmbShieldsDatabase,\n'
        '          base::Unretained(this)));\n', rel)
if 'ProfileNetworkContextService::EnsureTmbShieldsDatabaseLoaded' not in text:
    methods = """void ProfileNetworkContextService::EnsureTmbShieldsDatabaseLoaded() {
  const int revision =
      profile_->GetPrefs()->GetInteger("tmb.shields.database_revision");
  if (revision == tmb_database_revision_) return;
  tmb_database_revision_ = revision;
  tmb_ads_list_.clear();
  tmb_tracking_list_.clear();
  tmb_filter_data_.reset();
  if (!TmbReadShieldsDatabaseFiles(profile_->GetPath(), &tmb_ads_list_,
                                   &tmb_tracking_list_)) {
    tmb_ads_list_.clear();
    tmb_tracking_list_.clear();
    return;
  }
  tmb_filter_data_ = net::tmb::ParseFilterData(tmb_ads_list_, tmb_tracking_list_);
}

bool ProfileNetworkContextService::TmbShieldsRuntimeDatabaseActive() {
  EnsureTmbShieldsDatabaseLoaded();
  return static_cast<bool>(tmb_filter_data_);
}

std::string ProfileNetworkContextService::TmbCosmeticCSSForHost(
    std::string_view host, bool block_ads, bool block_tracking) {
  EnsureTmbShieldsDatabaseLoaded();
  if (!tmb_filter_data_) return {};
  return net::tmb::BuildCosmeticCSS(*tmb_filter_data_, host, block_ads,
                                    block_tracking);
}

void ProfileNetworkContextService::UpdateTmbShieldsDatabase() {
  EnsureTmbShieldsDatabaseLoaded();
  const std::string ads = tmb_ads_list_;
  const std::string tracking = tmb_tracking_list_;
  profile_->ForEachLoadedStoragePartition(
      [&ads, &tracking](content::StoragePartition* partition) {
        partition->GetNetworkContext()->SetTmbShieldsDatabase(ads, tracking);
      });
}

"""
    anchor = 'void ProfileNetworkContextService::UpdateAcceptLanguage() {\n'
    if anchor not in text:
        raise SystemExit('error: profile UpdateAcceptLanguage anchor missing')
    text = insert_before(text, anchor, methods, rel)
if 'ProfileNetworkContextService::TmbProceduralRulesForHost' not in text:
    anchor_rules = 'void ProfileNetworkContextService::UpdateTmbShieldsDatabase() {\n'
    if anchor_rules not in text:
        raise SystemExit('error: profile procedural update anchor missing')
    method_rules = '''std::string ProfileNetworkContextService::TmbProceduralRulesForHost(
    std::string_view host, bool block_ads, bool block_tracking) {
  EnsureTmbShieldsDatabaseLoaded();
  if (!tmb_filter_data_) return {};
  return net::tmb::BuildProceduralRules(*tmb_filter_data_, host, block_ads,
                                        block_tracking);
}

'''
    text = insert_before(text, anchor_rules, method_rules, rel)
if 'ProfileNetworkContextService::TmbCSPForURL' not in text:
    anchor_csp = 'void ProfileNetworkContextService::UpdateTmbShieldsDatabase() {\n'
    if anchor_csp not in text:
        raise SystemExit('error: profile csp update anchor missing')
    method_csp = """std::string ProfileNetworkContextService::TmbCSPForURL(
    const GURL& url, bool block_ads, bool block_tracking) {
  EnsureTmbShieldsDatabaseLoaded();
  if (!tmb_filter_data_)
    return net::tmb::BuildCSP(url, nullptr, block_ads, block_tracking);
  return net::tmb::BuildCSP(url, tmb_filter_data_.get(), block_ads,
                            block_tracking);
}

"""
    text = insert_before(text, anchor_csp, method_csp, rel)
if 'network_context_params->tmb_ads_list' not in text:
    anchor = """  network_context_params->tmb_block_tracking =
      profile_->GetPrefs()->GetBoolean("tmb.shields.tracking");
"""
    if anchor not in text:
        raise SystemExit('error: profile network context params TMB anchor missing')
    text = insert_after(text, anchor,
        '  EnsureTmbShieldsDatabaseLoaded();\n'
        '  network_context_params->tmb_ads_list = tmb_ads_list_;\n'
        '  network_context_params->tmb_tracking_list = tmb_tracking_list_;\n', rel)
write(rel, text)

# --- chrome/browser/ui/webui/settings/settings_ui.cc -----------------------
rel = 'chrome/browser/ui/webui/settings/settings_ui.cc'
text = read(rel)
text = add_includes(text, [
    'base/files/file_path.h',
    'base/task/sequenced_task_runner.h',
    'base/files/file_util.h',
    'base/functional/bind.h',
    'base/time/time.h',
    'content/public/browser/storage_partition.h',
    'content/public/browser/web_ui_message_handler.h',
    'net/traffic_annotation/network_traffic_annotation.h',
    'services/network/public/cpp/resource_request.h',
    'services/network/public/cpp/shared_url_loader_factory.h',
    'services/network/public/cpp/simple_url_loader.h',
    'services/network/public/mojom/url_loader_factory.mojom.h',
    'url/gurl.h',
])
if '#include <optional>' not in text:
    text = replace_once(text, '#include <memory>\n', '#include <memory>\n#include <optional>\n', rel)
if 'class TmbShieldsUpdateHandler final' in text:
    text = text.replace('if (args.empty() || !args[0].is_int()) return;',
                        'if (args.empty() || !args[0].is_string()) return;')
    text = text.replace('if (pending_callback_id_ >= 0 || current_loader_) {',
                        'if (!pending_callback_id_.empty() || current_loader_) {')
    text = text.replace('pending_callback_id_ = args[0].GetInt();',
                        'pending_callback_id_ = args[0].GetString();')
    text = text.replace('int pending_callback_id_ = -1;',
                        'std::string pending_callback_id_;')
    text = text.replace('if (pending_callback_id_ >= 0) {',
                        'if (!pending_callback_id_.empty()) {')
    text = text.replace('pending_callback_id_ = -1;',
                        'pending_callback_id_.clear();')
    text = text.replace('      StartDownload(/*which=*/1);',
                        '      base::SequencedTaskRunner::GetCurrentDefault()->PostTask(\n'
                        '          FROM_HERE, base::BindOnce(&TmbShieldsUpdateHandler::StartDownload,\n'
                        '                                    base::Unretained(this), 1));')
if 'class TmbShieldsUpdateHandler final' not in text:
    handler = r"""class TmbShieldsUpdateHandler final : public content::WebUIMessageHandler {
 public:
  TmbShieldsUpdateHandler() = default;
  ~TmbShieldsUpdateHandler() override = default;

  void RegisterMessages() override {
    web_ui()->RegisterMessageCallback(
        "tmbGetShieldsDatabaseStatus",
        base::BindRepeating(&TmbShieldsUpdateHandler::HandleGetStatus,
                            base::Unretained(this)));
    web_ui()->RegisterMessageCallback(
        "tmbUpdateShieldsDatabase",
        base::BindRepeating(&TmbShieldsUpdateHandler::HandleUpdate,
                            base::Unretained(this)));
  }

 private:
  static constexpr char kAdsUrl[] =
      "https://easylist.to/easylist/easylist.txt";
  static constexpr char kTrackingUrl[] =
      "https://easylist.to/easylist/easyprivacy.txt";

  Profile* GetProfile() {
    return Profile::FromWebUI(web_ui())->GetOriginalProfile();
  }

  base::FilePath DatabaseDir() {
    return GetProfile()->GetPath().AppendASCII("TmbShields");
  }

  std::string StatusText() {
    const base::FilePath dir = DatabaseDir();
    const std::optional<int64_t> ads =
        base::GetFileSize(dir.AppendASCII("easylist.txt"));
    const std::optional<int64_t> tracking =
        base::GetFileSize(dir.AppendASCII("easyprivacy.txt"));
    if (ads && tracking && *ads > 0 && *tracking > 0) {
      return "Using updated EasyList (" + std::to_string(*ads) +
             " bytes) + EasyPrivacy (" + std::to_string(*tracking) +
             " bytes).";
    }
    return "Using built-in EasyList + EasyPrivacy.";
  }

  void HandleGetStatus(const base::ListValue& args) {
    AllowJavascript();
    if (args.empty()) return;
    ResolveJavascriptCallback(args[0], base::Value(StatusText()));
  }

  void HandleUpdate(const base::ListValue& args) {
    AllowJavascript();
    if (args.empty() || !args[0].is_string()) return;
    if (!pending_callback_id_.empty() || current_loader_) {
      ResolveJavascriptCallback(args[0], base::Value("Update already in progress"));
      return;
    }
    pending_callback_id_ = args[0].GetString();
    StartDownload(/*which=*/0);
  }

  void StartDownload(int which) {
    auto request = std::make_unique<network::ResourceRequest>();
    request->url = GURL(which == 0 ? kAdsUrl : kTrackingUrl);
    request->method = "GET";
    url_loader_factory_ = GetProfile()
                              ->GetDefaultStoragePartition()
                              ->GetURLLoaderFactoryForBrowserProcess();
    auto loader = network::SimpleURLLoader::Create(
        std::move(request),
        net::DefineNetworkTrafficAnnotation("tmb_shields_database_update", R"(
          semantics {
            sender: "TMB Shields"
            description: "Downloads EasyList and EasyPrivacy filter lists for local ad blocking."
            trigger: "User presses Update database in TMB Settings."
            data: "No user data is sent; only the filter-list URL is requested."
            destination: WEBSITE("https://easylist.to")
          }
          policy {
            cookies_allowed: NO
            setting: "Only requested when the user explicitly presses Update database."
          }
        )"));
    loader->SetTimeoutDuration(base::Seconds(60));
    current_loader_ = std::move(loader);
    current_loader_->DownloadToString(
        url_loader_factory_.get(),
        base::BindOnce(&TmbShieldsUpdateHandler::OnDownloaded,
                       base::Unretained(this), which),
        network::SimpleURLLoader::kMaxBoundedStringDownloadSize);
  }

  void OnDownloaded(int which, std::optional<std::string> body) {
    if (!body || body->size() < 10000) {
      FinishUpdate("Update failed: could not download the filter list.");
      return;
    }
    if (which == 0) {
      if (body->find("! Title: EasyList") == std::string::npos) {
        FinishUpdate("Update failed: downloaded file is not EasyList.");
        return;
      }
      pending_ads_ = std::move(*body);
      base::SequencedTaskRunner::GetCurrentDefault()->PostTask(
          FROM_HERE, base::BindOnce(&TmbShieldsUpdateHandler::StartDownload,
                                    base::Unretained(this), 1));
      return;
    }
    if (body->find("! Title: EasyPrivacy") == std::string::npos) {
      FinishUpdate("Update failed: downloaded file is not EasyPrivacy.");
      return;
    }
    pending_tracking_ = std::move(*body);
    ApplyPending();
  }

  void ApplyPending() {
    const base::FilePath dir = DatabaseDir();
    if (!base::CreateDirectory(dir) ||
        !base::WriteFile(dir.AppendASCII("easylist.txt"), pending_ads_) ||
        !base::WriteFile(dir.AppendASCII("easyprivacy.txt"),
                         pending_tracking_)) {
      FinishUpdate("Update failed: could not save the filter files.");
      return;
    }
    auto* prefs = GetProfile()->GetPrefs();
    prefs->SetInteger("tmb.shields.database_revision",
                      prefs->GetInteger("tmb.shields.database_revision") + 1);
    pending_ads_.clear();
    pending_tracking_.clear();
    FinishUpdate("Database updated. New page loads use the updated lists.");
  }

  void FinishUpdate(std::string message) {
    current_loader_.reset();
    url_loader_factory_ = nullptr;
    if (!pending_callback_id_.empty()) {
      ResolveJavascriptCallback(base::Value(pending_callback_id_),
                                base::Value(std::move(message)));
      pending_callback_id_.clear();
    }
  }

  std::string pending_callback_id_;
  std::string pending_ads_;
  std::string pending_tracking_;
  std::unique_ptr<network::SimpleURLLoader> current_loader_;
  scoped_refptr<network::SharedURLLoaderFactory> url_loader_factory_;
};

"""
    if 'class TmbPortExceptionsHandler final' in text:
        text = insert_before(text, 'class TmbPortExceptionsHandler final', handler, rel)
    else:
        text = insert_before(text, 'namespace settings {\n',
                             'namespace {\n\n' + handler + '}  // namespace\n\n', rel)
if 'make_unique<TmbShieldsUpdateHandler>()' not in text:
    anchor = '  AddSettingsPageUIHandler(std::make_unique<AccessibilityMainHandler>());\n'
    if anchor not in text:
        raise SystemExit('error: settings_ui handler anchor missing')
    text = insert_after(text, anchor,
        '  AddSettingsPageUIHandler(std::make_unique<TmbShieldsUpdateHandler>());\n', rel)
write(rel, text)

# --- settings route / menu / controller -----------------------------------
rel = 'chrome/browser/resources/settings/router.ts'
text = read(rel)
if 'TMB_SHIELDS_DATABASE' not in text:
    anchor = '  TMB_ALLOWED_PORTS: Route;\n'
    if anchor not in text:
        raise SystemExit('error: router.ts TMB anchor missing')
    text = insert_after(text, anchor, '  TMB_SHIELDS_DATABASE: Route;\n', rel)
write(rel, text)

rel = 'chrome/browser/resources/settings/route.ts'
text = read(rel)
if 'r.TMB_SHIELDS_DATABASE' not in text:
    anchor = "  r.TMB_ALLOWED_PORTS = r.BASIC.createSection(\n      '/allowedPorts', 'tmbAllowedPorts', 'Allowed URL');\n"
    if anchor not in text:
        raise SystemExit('error: route.ts TMB anchor missing')
    text = insert_after(text, anchor,
        "  r.TMB_SHIELDS_DATABASE = r.BASIC.createSection(\n"
        "      '/shieldsDatabase', 'tmbShieldsDatabase', 'Shields database');\n", rel)
write(rel, text)

rel = 'chrome/browser/resources/settings/settings_menu/settings_menu.html.ts'
text = read(rel)
if 'tmb-shields-database-menu' not in text:
    anchor = """    <a role="menuitem" id="tmb-ports-menu" href="/allowedPorts" class="cr-nav-menu-item">
"""
    if anchor not in text:
        raise SystemExit('error: settings_menu TMB anchor missing')
    item = """    <a role="menuitem" id="tmb-shields-database-menu"
        href="/shieldsDatabase" class="cr-nav-menu-item">
      <cr-icon icon="settings:security"></cr-icon>
      Shields database
      <cr-ripple></cr-ripple>
    </a>
"""
    text = insert_before(text, anchor, item, rel)
write(rel, text)

rel = 'chrome/browser/resources/settings/settings_main/settings_main.ts'
text = read(rel)
if 'sendWithPromise' not in text:
    text = replace_once(text,
        "import {assert} from 'tmb://resources/js/assert.js';\n",
        "import {assert} from 'tmb://resources/js/assert.js';\n"
        "import {sendWithPromise} from 'tmb://resources/js/cr.js';\n", rel)
if 'initializeTmbShieldsDatabase_()' not in text:
    anchor = '    this.initializeTmbPortExceptions_();\n'
    if anchor not in text:
        anchor = '  override connectedCallback() {\n    super.connectedCallback();\n'
        if anchor not in text:
            raise SystemExit('error: settings_main.ts connectedCallback anchor missing')
        text = insert_after(text, anchor,
            '    this.initializeTmbShieldsDatabase_();\n', rel)
    else:
        text = insert_after(text, anchor,
            '    this.initializeTmbShieldsDatabase_();\n', rel)
method = """  private initializeTmbShieldsDatabase_() {
    const button = this.shadowRoot.querySelector<HTMLButtonElement>('#tmbShieldsUpdate');
    const status = this.shadowRoot.querySelector<HTMLElement>('#tmbShieldsStatus');
    const updateStatus = this.shadowRoot.querySelector<HTMLElement>('#tmbShieldsUpdateStatus');
    if (!button || !status || !updateStatus || button.dataset['tmbBound'] === '1') return;
    button.dataset['tmbBound'] = '1';
    const refresh = async () => {
      status.textContent = await sendWithPromise<string>('tmbGetShieldsDatabaseStatus');
    };
    button.addEventListener('click', async () => {
      button.disabled = true;
      updateStatus.textContent = 'Downloading EasyList and EasyPrivacy…';
      try {
        updateStatus.textContent = await sendWithPromise<string>('tmbUpdateShieldsDatabase');
      } catch (error) {
        updateStatus.textContent = error instanceof Error ? error.message : 'Update failed.';
      } finally {
        button.disabled = false;
        await refresh();
      }
    });
    void refresh();
  }

"""
if 'private initializeTmbShieldsDatabase_()' not in text:
    anchor = '  private onInSearchModeChanged_(inSearchMode: boolean) {\n'
    if anchor not in text:
        raise SystemExit('error: settings_main.ts method anchor missing')
    text = insert_before(text, anchor, method, rel)
write(rel, text)
PY

# Keep the Shields bubble comment accurate: the updater is the Settings page.
toolbar="$src/chrome/browser/ui/views/toolbar/toolbar_view.cc"
if [[ -f "$toolbar" ]]; then
  sed -i 's|// TMB Shields has no extension, service, telemetry or remote filter updater\.|// TMB Shields has no extension, service or telemetry; list updates run only from Settings.|' "$toolbar"
fi
printf 'TMB Shields database updater UI/runtime applied.\n'
