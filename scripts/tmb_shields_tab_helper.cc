#include "chrome/browser/tmb_shields_tab_helper.h"

#include <limits>

#include "base/functional/bind.h"
#include "chrome/browser/net/profile_network_context_service.h"
#include "chrome/browser/net/profile_network_context_service_factory.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/common/chrome_render_frame.mojom.h"
#include "components/prefs/pref_service.h"
#include "content/public/browser/navigation_handle.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "net/base/net_errors.h"
#include "mojo/public/cpp/bindings/associated_remote.h"
#include "third_party/blink/public/mojom/loader/resource_load_info.mojom.h"
#include "third_party/blink/public/common/associated_interfaces/associated_interface_provider.h"

WEB_CONTENTS_USER_DATA_KEY_IMPL(TmbShieldsTabHelper);

TmbShieldsTabHelper::TmbShieldsTabHelper(content::WebContents* contents)
    : content::WebContentsObserver(contents),
      content::WebContentsUserData<TmbShieldsTabHelper>(*contents),
      profile_(Profile::FromBrowserContext(contents->GetBrowserContext())
                   ->GetOriginalProfile()) {
  registrar_.Init(profile_->GetPrefs());
  registrar_.Add("tmb.shields.adblock",
      base::BindRepeating(&TmbShieldsTabHelper::UpdateAll,
                          base::Unretained(this)));
  registrar_.Add("tmb.shields.database_revision",
      base::BindRepeating(&TmbShieldsTabHelper::UpdateAll,
                          base::Unretained(this)));
  UpdateAll();
}
TmbShieldsTabHelper::~TmbShieldsTabHelper() = default;
void TmbShieldsTabHelper::RenderFrameCreated(content::RenderFrameHost* frame) {
  UpdateFrame(frame, frame ? frame->GetLastCommittedURL() : GURL());
}
void TmbShieldsTabHelper::ReadyToCommitNavigation(
    content::NavigationHandle* navigation) {
  UpdateFrame(navigation->GetRenderFrameHost(), navigation->GetURL());
}
void TmbShieldsTabHelper::DidFinishNavigation(
    content::NavigationHandle* navigation) {
  if (navigation->IsInPrimaryMainFrame() && navigation->HasCommitted() &&
      !navigation->IsSameDocument()) {
    blocked_request_count_ = 0;
  }
}
void TmbShieldsTabHelper::ResourceLoadComplete(
    content::RenderFrameHost*,
    const content::GlobalRequestID&,
    const GURL& original_url,
    const blink::mojom::ResourceLoadInfo& resource_load_info) {
  if (resource_load_info.net_error != net::ERR_BLOCKED_BY_CLIENT ||
      !original_url.SchemeIsHTTPOrHTTPS() ||
      !web_contents()->GetPrimaryMainFrame() ||
      !web_contents()->GetPrimaryMainFrame()->GetLastCommittedURL()
           .SchemeIsHTTPOrHTTPS()) {
    return;
  }
  if (blocked_request_count_ <
      std::numeric_limits<std::uint32_t>::max())
    ++blocked_request_count_;
}
void TmbShieldsTabHelper::UpdateAll() {
  web_contents()->ForEachRenderFrameHost(
      [this](content::RenderFrameHost* frame) {
        UpdateFrame(frame, frame ? frame->GetLastCommittedURL() : GURL());
      });
}
void TmbShieldsTabHelper::UpdateFrame(content::RenderFrameHost* frame,
                                      const GURL& url) {
  if (!frame || !frame->IsRenderFrameLive()) return;
  mojo::AssociatedRemote<chrome::mojom::ChromeRenderFrame> remote;
  frame->GetRemoteAssociatedInterfaces()->GetInterface(&remote);
  auto* service = ProfileNetworkContextServiceFactory::GetForContext(profile_);
  const bool runtime_database =
      service && service->TmbShieldsRuntimeDatabaseActive();
  const bool block_ads =
      profile_->GetPrefs()->GetBoolean("tmb.shields.adblock");
  const bool block_tracking =
      profile_->GetPrefs()->GetBoolean("tmb.shields.tracking");
  const std::string css =
      runtime_database ? service->TmbCosmeticCSSForHost(
                             url.host(), block_ads, block_tracking)
                       : std::string();
  const std::string procedural =
      runtime_database ? service->TmbProceduralRulesForHost(
                             url.host(), block_ads, block_tracking)
                       : std::string();
  const std::string csp = service
      ? service->TmbCSPForURL(url, block_ads, block_tracking)
      : std::string();
  remote->SetTmbShields(block_ads, block_tracking, runtime_database, css,
                        procedural, csp);
}
