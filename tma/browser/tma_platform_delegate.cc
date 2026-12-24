// Owner: Time And Time Studio
// Date: 2026-10-09 08:50 +0700

#include "tma/browser/tma_platform_delegate.h"

#include <cstdint>
#include <cmath>
#include <string>
#include <string_view>
#include <utility>

#include "base/check.h"
#include "base/task/single_thread_task_runner.h"
#include "base/location.h"
#include "base/strings/utf_string_conversions.h"
#include "content/public/browser/file_select_listener.h"
#include "content/public/browser/web_contents.h"
#include "content/browser/renderer_host/render_widget_host_view_base.h"
#include "content/shell/browser/shell.h"
#include "content/shell/browser/shell_file_select_helper.h"
#include "third_party/skia/include/core/SkColor.h"
#include "tma/browser/tma_view.h"
#include "tma/browser/tma_widget_delegate.h"
#if defined(TMA_ENABLE_KMS_PREVIEW)
#include "base/functional/bind.h"
#include "base/strings/string_number_conversions.h"
#include "tma/browser/tma_frame_sink_capture.h"
#include "tma/browser/tma_title_parser.h"
#include "tma/browser/tma_kms_overlay_bridge.h"
#endif
#include "ui/aura/window.h"
#include "ui/aura/window_tree_host.h"
#include "ui/color/color_id.h"
#include "ui/color/color_provider.h"
#include "ui/display/screen.h"
#include "ui/gfx/geometry/rect.h"
#include "ui/views/controls/webview/web_contents_set_background_color.h"
#include "ui/views/test/desktop_test_views_delegate.h"
#include "ui/views/widget/desktop_aura/desktop_screen.h"
#include "ui/views/widget/widget.h"
#include "ui/views/widget/widget_delegate.h"
#include "ui/wm/core/wm_state.h"
#if defined(TMA_ENABLE_KMS_PREVIEW)
#include "url/gurl.h"
#include "url/origin.h"
#endif

namespace tma {

struct TmaPlatformDelegate::TmaPlatformData {
  std::unique_ptr<wm::WMState> wm_state;
  std::unique_ptr<display::Screen> screen;
  std::unique_ptr<views::ViewsDelegate> views_delegate;
#if defined(TMA_ENABLE_KMS_PREVIEW)
  std::unique_ptr<TmaKmsOverlayBridge> overlay_bridge;
#endif
};

namespace {

TmaView* TmaViewForWidget(views::Widget* widget) {
  return static_cast<TmaView*>(widget->widget_delegate()->GetContentsView());
}

#if defined(TMA_ENABLE_KMS_PREVIEW)
struct OverlayCaptureSpec {
  uint32_t layer_id = 0;
  int x = 0, y = 0, width = 0, height = 0;
  int viewport_width = 0, viewport_height = 0;
  int opacity = 100, fps = 30;
  OverlayCrop crop;
};

bool IsTmsOrigin(const GURL& url) {
  const GURL startup(TMA_STARTUP_URL);
  return url.SchemeIs("http") &&
      (url.host() == "127.0.0.1" || url.host() == "localhost") &&
      url::Origin::Create(url) == url::Origin::Create(startup);
}

void PublishOverlayFrame(TmaKmsOverlayBridge* bridge,
    std::shared_ptr<TmaOverlayCaptureSettings> settings,
    gfx::NativePixmapHandle handle, const gfx::Size& size,
    const gfx::Rect& content, uint32_t format, base::TimeTicks capture_time,
    std::unique_ptr<TmaFrameSinkFrameLease> lease) {
  if (!bridge || !settings) return;
  OverlayRectangle source{}, destination{};
  const auto& rect = settings->destination;
  if (!CropOverlayGeometry({content.x(), content.y(), content.width(), content.height()},
      {rect.x(), rect.y(), rect.width(), rect.height()}, settings->crop, &source, &destination)) return;
  bridge->Publish(settings->layer_id, std::move(handle), size,
      gfx::Rect(source.x, source.y, source.width, source.height), format,
      gfx::Rect(destination.x, destination.y, destination.width, destination.height),
      settings->opacity, capture_time, std::move(lease));
}

bool ParseOverlayCaptureSpec(const GURL& url, OverlayCaptureSpec* spec) {
  if (!spec || !IsTmsOrigin(url) ||
      url.path() != "/overlay-capture.html")
    return false;
  std::string query(url.query());
  size_t start = 0;
  while (start < query.size()) {
    const size_t end = query.find('&', start);
    const std::string item = query.substr(start, end - start);
    const size_t equal = item.find('=');
    if (equal != std::string::npos) {
      const std::string key = item.substr(0, equal);
      if (key == "cl" || key == "ct" || key == "cr" || key == "cb") {
        double crop = 0;
        if (!base::StringToDouble(item.substr(equal + 1), &crop) ||
            !std::isfinite(crop) || crop < 0 || crop >= 1) return false;
        const int basis_points = static_cast<int>(std::lround(crop * 10000));
        if (key == "cl") spec->crop.left = basis_points;
        else if (key == "ct") spec->crop.top = basis_points;
        else if (key == "cr") spec->crop.right = basis_points;
        else spec->crop.bottom = basis_points;
      }
      int value = 0;
      if (base::StringToInt(item.substr(equal + 1), &value)) {
        if (key == "layer") spec->layer_id = static_cast<uint32_t>(value);
        else if (key == "x") spec->x = value;
        else if (key == "y") spec->y = value;
        else if (key == "width") spec->width = value;
        else if (key == "height") spec->height = value;
        else if (key == "vw") spec->viewport_width = value;
        else if (key == "vh") spec->viewport_height = value;
        else if (key == "opacity") spec->opacity = value;
        else if (key == "fps") spec->fps = value;
      }
    }
    if (end == std::string::npos) break;
    start = end + 1;
  }
  OverlayRectangle visible_source{}, visible_destination{};
  return spec->layer_id < 4 && spec->x >= -3840 && spec->x <= 8192 &&
      spec->y >= -2160 && spec->y <= 8192 && spec->width > 0 &&
      spec->width <= 8192 && spec->height > 0 && spec->height <= 8192 &&
      spec->viewport_width >= 16 && spec->viewport_width <= 1920 &&
      spec->viewport_height >= 16 && spec->viewport_height <= 1080 &&
      spec->opacity >= 0 && spec->opacity <= 100 &&
      (spec->fps == 30 || spec->fps == 60) &&
      CropOverlayGeometry({0, 0, spec->viewport_width, spec->viewport_height},
          {spec->x, spec->y, spec->width, spec->height}, spec->crop,
          &visible_source, &visible_destination);
}
#endif

}  // namespace

TmaPlatformDelegate::TmaPlatformDelegate() = default;

TmaPlatformDelegate::~TmaPlatformDelegate() = default;

void TmaPlatformDelegate::Initialize(const gfx::Size& default_window_size) {
  platform_ = std::make_unique<TmaPlatformData>();
  platform_->wm_state = std::make_unique<wm::WMState>();
  if (!display::Screen::HasScreen()) {
    platform_->screen = views::CreateDesktopScreen();
  }
  platform_->views_delegate =
      std::make_unique<views::DesktopTestViewsDelegate>();
#if defined(TMA_ENABLE_KMS_PREVIEW)
  platform_->overlay_bridge = std::make_unique<TmaKmsOverlayBridge>();
#endif
}

void TmaPlatformDelegate::CreatePlatformWindow(content::Shell* shell,
                                               const gfx::Size& initial_size) {
  DCHECK(!shell_data_map_.contains(shell));
  if (!main_shell_ && !main_window_closed_) main_shell_ = shell;
  TmaShellData& shell_data = shell_data_map_[shell];
  shell_data.content_size = initial_size;

  auto widget_delegate = std::make_unique<TmaWidgetDelegate>();
  widget_delegate->SetContentsView(std::make_unique<TmaView>(shell));
  // Enables resize / maximize / minimize / fullscreen. NativeWidgetAura reads
  // these from the delegate during InitNativeWidget() and publishes them as the
  // window's kResizeBehavior bits, which is what makes WindowEventFilterLinux
  // honour the HTCAPTION / HTLEFT / ... results produced by TmaFrameView
  // (caption drag, border resize, double-click-to-maximize).
  widget_delegate->SetHasWindowSizeControls(true);
  // No SetTitle(): TMA's window carries no title at all. That is not the same
  // as having no SetTitle() override -- see SetTitle() further down.
  // Deliberately not calling SetOwnedByWidget(): that pass key is only
  // constructible by friends of views::WidgetDelegate. TmaShellData owns the
  // delegate instead.
  shell_data.widget_delegate = std::move(widget_delegate);

  shell_data.window_widget = new views::Widget();
  views::Widget::InitParams params(
      views::Widget::InitParams::NATIVE_WIDGET_OWNS_WIDGET);
  params.bounds = gfx::Rect(initial_size);
  // TMA draws its own top bar, so the platform must not decorate the window.
  params.remove_standard_frame = true;
  params.delegate = shell_data.widget_delegate.get();
  // Wayland's xdg_toplevel_set_app_id, which is what the compositor matches a
  // window against when placing it in a taskbar or dock. The equivalent
  // wm_class_name / wm_class_class pair is deliberately not set: its only
  // reader is ui/ozone/platform/x11/x11_window.cc:417, and this build has
  // ozone_platform_x11 off, so nothing would ever pick the value up.
  params.wayland_app_id = TMA_APP_ID;

  shell_data.window_widget->Init(std::move(params));
}

gfx::NativeWindow TmaPlatformDelegate::GetNativeWindow(content::Shell* shell) {
  return GetShellData(shell).window_widget->GetNativeWindow();
}

void TmaPlatformDelegate::CleanUp(content::Shell* shell) {
  // Called from ~Shell(), i.e. while CloseNow() is still unwinding; the entry
  // must be dropped here so that DestroyShell() cannot touch it afterwards.
  // Dropping it also releases the WidgetDelegate, which is safe at this point
  // because the Widget is already inside Widget::DestroyRootView() -- the same
  // point in teardown at which content shell's own delegate is gone.
  DCHECK(shell_data_map_.contains(shell));
#if defined(TMA_ENABLE_KMS_PREVIEW)
  auto found = shell_data_map_.find(shell);
  if (found != shell_data_map_.end() && found->second.is_overlay_capture) {
    if (found->second.overlay_capture) found->second.overlay_capture->Stop();
    if (platform_ && platform_->overlay_bridge &&
        found->second.overlay_settings)
      platform_->overlay_bridge->Clear(
          found->second.overlay_settings->layer_id);
  }
#endif
  shell_data_map_.erase(shell);
}

void TmaPlatformDelegate::SetContents(content::Shell* shell) {
  TmaShellData& shell_data = GetShellData(shell);
  views::Widget* widget = shell_data.window_widget;

#if defined(TMA_ENABLE_KMS_PREVIEW)
  OverlayCaptureSpec overlay_spec;
  shell_data.is_overlay_capture = ParseOverlayCaptureSpec(
      shell->web_contents()->GetVisibleURL(), &overlay_spec);
  if (shell_data.is_overlay_capture) {
    shell_data.content_size = gfx::Size(overlay_spec.viewport_width,
                                        overlay_spec.viewport_height);
    shell_data.overlay_settings =
        std::make_shared<TmaOverlayCaptureSettings>();
    shell_data.overlay_settings->layer_id = overlay_spec.layer_id;
    shell_data.overlay_settings->destination = gfx::Rect(
        overlay_spec.x, overlay_spec.y, overlay_spec.width,
        overlay_spec.height);
    shell_data.overlay_settings->opacity = overlay_spec.opacity / 100.f;
    shell_data.overlay_settings->fps = overlay_spec.fps;
    shell_data.overlay_settings->crop = overlay_spec.crop;
  }
#endif

  TmaViewForWidget(widget)->SetWebContents(shell->web_contents(),
                                           shell_data.content_size);

#if defined(TMA_ENABLE_KMS_PREVIEW)
  if (shell_data.is_overlay_capture) {
    widget->SetBounds(gfx::Rect(shell_data.content_size));
    // Keep the hidden WebContents visible to Viz so its FrameSink capturer
    // continues to receive GPU-backed overlay frames without exposing a
    // second native window or including it in the KMS desktop capture.
    shell->web_contents()->WasShown();
    auto capture = std::make_unique<TmaFrameSinkCapture>();
    TmaKmsOverlayBridge* bridge = platform_->overlay_bridge.get();
    const auto settings = shell_data.overlay_settings;
    if (capture->Start(static_cast<content::RenderWidgetHostViewBase*>(
                           shell->web_contents()->GetRenderWidgetHostView()),
                       shell_data.content_size, overlay_spec.fps,
          base::BindRepeating(&PublishOverlayFrame, bridge, settings))) {
      shell_data.overlay_capture = std::move(capture);
    }
    views::WebContentsSetBackgroundColor::CreateForWebContentsWithColor(
        shell->web_contents(), SkColorSetARGB(0, 0, 0, 0));
    return;
  }
#endif

  const SkColor background =
#if defined(TMA_ENABLE_KMS_PREVIEW)
      SK_ColorTRANSPARENT;
#else
      widget->GetColorProvider()->GetColor(ui::kColorWindowBackground);
#endif
  views::WebContentsSetBackgroundColor::CreateForWebContentsWithColor(
      shell->web_contents(), background);

  widget->GetNativeWindow()->GetHost()->Show();
  widget->Show();

  shell_data.fullscreen_observer =
      std::make_unique<TmaFullscreenObserver>(shell->web_contents(), widget);
}

void TmaPlatformDelegate::ResizeWebContent(content::Shell* shell,
                                           const gfx::Size& content_size) {
  shell->web_contents()->Resize(gfx::Rect(content_size));
}

void TmaPlatformDelegate::EnableUIControl(content::Shell* shell,
                                          UIControl control,
                                          bool is_enabled) {
  // TMA has no toolbar: there is nothing to enable or disable.
}

void TmaPlatformDelegate::SetAddressBarURL(content::Shell* shell,
                                           const GURL& url) {
  // TMA has no address bar.
}

void TmaPlatformDelegate::SetIsLoading(content::Shell* shell, bool loading) {}

// Empty, but overriding it is load-bearing: the content shell base class
// dereferences a per-shell map TMA never populates. See the declaration.
void TmaPlatformDelegate::SetTitle(content::Shell* shell,
                                   const std::u16string& title) {
#if defined(TMA_ENABLE_KMS_PREVIEW)
  // TMS reports the preview canvas rectangle through document.title. The
  // normal title remains invisible in TMA; accept coordinates only from the
  // local TMS UI origin and clamp them before updating the native GPU layer.
  const GURL& url = shell->web_contents()->GetLastCommittedURL();
  const std::string encoded = base::UTF16ToUTF8(title);
  int x = 0, y = 0, width = 0, height = 0;
  if (IsTmsOrigin(url) &&
      ParseTmsTitle(encoded, "TMS_PREVIEW:", {&x, &y, &width, &height}) &&
      x >= 0 && y >= 0 &&
      width > 0 && height > 0 && x < 8192 && y < 8192 && width <= 8192 &&
      height <= 8192) {
    TmaViewForWidget(GetShellData(shell).window_widget)
        ->SetKmsPreviewBounds(gfx::Rect(x, y, width, height));
  } else {
    TmaViewForWidget(GetShellData(shell).window_widget)
        ->SetKmsPreviewBounds(gfx::Rect());
  }
  auto& shell_data = GetShellData(shell);
  const bool local_overlay_page =
      IsTmsOrigin(url) &&
      url.path() == "/overlay-capture.html";
  if (local_overlay_page) {
    int layer = 0;
    int overlay_x = 0, overlay_y = 0, overlay_width = 0, overlay_height = 0;
    int opacity = 100, fps = 30, viewport_width = 640, viewport_height = 360;
    OverlayCrop crop;
    OverlayRectangle visible_source{}, visible_destination{};
    if (ParseTmsTitle(encoded, "TMS_OVERLAY:",
          {&layer, &overlay_x, &overlay_y, &overlay_width, &overlay_height,
           &opacity, &fps, &viewport_width, &viewport_height,
           &crop.left, &crop.top, &crop.right, &crop.bottom}) &&
        layer >= 0 && layer < 4 &&
        overlay_x >= -3840 && overlay_x <= 3840 && overlay_y >= -2160 && overlay_y <= 2160 && overlay_width > 0 &&
        overlay_height > 0 && overlay_width <= 8192 &&
        overlay_height <= 8192 && opacity >= 0 && opacity <= 100 &&
        (fps == 30 || fps == 60) && viewport_width >= 16 &&
        viewport_width <= 1920 && viewport_height >= 16 &&
        viewport_height <= 1080 &&
        CropOverlayGeometry({0, 0, viewport_width, viewport_height},
            {overlay_x, overlay_y, overlay_width, overlay_height}, crop,
            &visible_source, &visible_destination)) {
      // Shell::CreateNewWindow() calls SetContents() before LoadURL(), so the
      // initial URL is about:blank here. The page title is our first reliable
      // indication that this newly-created popup is an overlay capture page.
      // Start capture on that first title update and hide the popup widget.
      if (!shell_data.is_overlay_capture) {
        shell_data.is_overlay_capture = true;
        shell_data.overlay_settings =
            std::make_shared<TmaOverlayCaptureSettings>();
        views::Widget* widget = shell_data.window_widget;
        const gfx::Size viewport(viewport_width, viewport_height);
        shell_data.content_size = viewport;
        widget->SetBounds(gfx::Rect(viewport));
        widget->Hide();
        shell->web_contents()->WasShown();
        views::WebContentsSetBackgroundColor::CreateForWebContentsWithColor(
            shell->web_contents(), SkColorSetARGB(0, 0, 0, 0));

        auto capture = std::make_unique<TmaFrameSinkCapture>();
        TmaKmsOverlayBridge* bridge = platform_->overlay_bridge.get();
        const auto settings = shell_data.overlay_settings;
        if (capture->Start(
                static_cast<content::RenderWidgetHostViewBase*>(
                    shell->web_contents()->GetRenderWidgetHostView()),
                viewport, fps,
                base::BindRepeating(&PublishOverlayFrame, bridge, settings))) {
          shell_data.overlay_capture = std::move(capture);
        }
      }
      auto& settings = *shell_data.overlay_settings;
      if (settings.layer_id != static_cast<uint32_t>(layer) && platform_->overlay_bridge)
        platform_->overlay_bridge->Clear(settings.layer_id);
      settings.layer_id = layer;
      settings.destination = gfx::Rect(overlay_x, overlay_y, overlay_width,
                                       overlay_height);
      settings.opacity = opacity / 100.f;
      settings.fps = fps;
      settings.crop = crop;
      if (shell_data.overlay_capture) shell_data.overlay_capture->SetFps(fps);
      const gfx::Size viewport(viewport_width, viewport_height);
      if (shell_data.content_size != viewport) {
        shell_data.content_size = viewport;
        shell_data.window_widget->SetBounds(gfx::Rect(viewport));
        ResizeWebContent(shell, viewport);
        if (shell_data.overlay_capture) shell_data.overlay_capture->SetSize(viewport);
      }
    }
  }
#else
  (void)shell;
  (void)title;
#endif
}

bool TmaPlatformDelegate::DestroyShell(content::Shell* shell) {
  const bool closing_main = shell == main_shell_;
  if (closing_main) {
    main_shell_ = nullptr;
    main_window_closed_ = true;
  }
  TmaShellData& shell_data = GetShellData(shell);
  // CloseNow() destroys the widget, which destroys TmaView, which destroys the
  // Shell, which calls CleanUp() and erases |shell_data|. Do not touch
  // |shell_data| after this call. The observer holds a pointer to the widget,
  // so it goes first.
  shell_data.fullscreen_observer.reset();
  shell_data.window_widget->CloseNow();
  if (closing_main && !content::Shell::windows().empty()) {
    // Close children after this widget/Shell destruction has fully unwound.
    base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
        FROM_HERE, base::BindOnce([] { content::Shell::Shutdown(); }));
  }
  return true;
}

void TmaPlatformDelegate::RunFileChooser(
    content::RenderFrameHost* render_frame_host,
    scoped_refptr<content::FileSelectListener> listener,
    const blink::mojom::FileChooserParams& params) {
  content::ShellFileSelectHelper::RunFileChooser(render_frame_host,
                                                 std::move(listener), params);
}

TmaPlatformDelegate::TmaShellData& TmaPlatformDelegate::GetShellData(
    content::Shell* shell) {
  DCHECK(shell_data_map_.contains(shell));
  return shell_data_map_.find(shell)->second;
}

}  // namespace tma
