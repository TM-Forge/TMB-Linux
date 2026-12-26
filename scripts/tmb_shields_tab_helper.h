#ifndef CHROME_BROWSER_TMB_SHIELDS_TAB_HELPER_H_
#define CHROME_BROWSER_TMB_SHIELDS_TAB_HELPER_H_
#include <cstdint>
#include "base/memory/raw_ptr.h"
#include "components/prefs/pref_change_registrar.h"
#include "content/public/browser/global_request_id.h"
#include "content/public/browser/web_contents_observer.h"
#include "content/public/browser/web_contents_user_data.h"
#include "third_party/blink/public/mojom/loader/resource_load_info.mojom-forward.h"
#include "url/gurl.h"

class Profile;

class TmbShieldsTabHelper
    : public content::WebContentsObserver,
      public content::WebContentsUserData<TmbShieldsTabHelper> {
 public:
  ~TmbShieldsTabHelper() override;
  void RenderFrameCreated(content::RenderFrameHost* frame) override;
  void ReadyToCommitNavigation(content::NavigationHandle* navigation) override;
  void DidFinishNavigation(content::NavigationHandle* navigation) override;
  void ResourceLoadComplete(
      content::RenderFrameHost* render_frame_host,
      const content::GlobalRequestID& request_id,
      const GURL& original_url,
      const blink::mojom::ResourceLoadInfo& resource_load_info) override;
  std::uint32_t blocked_request_count() const { return blocked_request_count_; }

 private:
  friend class content::WebContentsUserData<TmbShieldsTabHelper>;
  explicit TmbShieldsTabHelper(content::WebContents* contents);
  void UpdateAll();
  void UpdateFrame(content::RenderFrameHost* frame, const GURL& url);
  raw_ptr<Profile> profile_;
  PrefChangeRegistrar registrar_;
  std::uint32_t blocked_request_count_ = 0;
  WEB_CONTENTS_USER_DATA_KEY_DECL();
};
#endif
