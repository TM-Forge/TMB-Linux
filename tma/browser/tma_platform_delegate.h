// Owner: Time And Time Studio
// Date: 2026-10-09 08:50 +0700

#ifndef TMA_BROWSER_TMA_PLATFORM_DELEGATE_H_
#define TMA_BROWSER_TMA_PLATFORM_DELEGATE_H_

#include <memory>
#include <string>
#include <cstdint>

#include "base/containers/flat_map.h"
#include "base/memory/raw_ptr.h"
#include "content/shell/browser/shell_platform_delegate.h"
#include "tma/browser/tma_fullscreen.h"
#include "ui/gfx/geometry/size.h"
#include "ui/gfx/geometry/rect.h"
#include "ui/gfx/native_ui_types.h"

class GURL;

namespace content {
class Shell;
}

namespace views {
class Widget;
class WidgetDelegate;
}  // namespace views

#if defined(TMA_ENABLE_KMS_PREVIEW)
#include "tma/browser/tma_overlay_geometry.h"
namespace tma {

#if defined(TMA_ENABLE_KMS_PREVIEW)
struct TmaOverlayCaptureSettings {
  uint32_t layer_id = 0;
  gfx::Rect destination;
  float opacity = 1.f;
  int fps = 30;
  OverlayCrop crop;
};
#endif
class TmaFrameSinkCapture;
}
#endif

namespace tma {

// Owns the TMA top-level widgets and the process wide UI state (wm state,
// screen, views delegate), mirroring content::ShellPlatformDelegate but with a
// client-side frame drawn by tma::TmaFrameView.
//
// The base class keeps its per-Shell map private, so TMA carries its own map
// instead of trying to reuse the base one.
class TmaPlatformDelegate : public content::ShellPlatformDelegate {
 public:
  TmaPlatformDelegate();
  TmaPlatformDelegate(const TmaPlatformDelegate&) = delete;
  TmaPlatformDelegate& operator=(const TmaPlatformDelegate&) = delete;
  ~TmaPlatformDelegate() override;

  // content::ShellPlatformDelegate:
  void Initialize(const gfx::Size& default_window_size) override;
  void CreatePlatformWindow(content::Shell* shell,
                            const gfx::Size& initial_size) override;
  gfx::NativeWindow GetNativeWindow(content::Shell* shell) override;
  void CleanUp(content::Shell* shell) override;
  void SetContents(content::Shell* shell) override;
  void ResizeWebContent(content::Shell* shell,
                        const gfx::Size& content_size) override;
  void EnableUIControl(content::Shell* shell,
                       UIControl control,
                       bool is_enabled) override;
  void SetAddressBarURL(content::Shell* shell, const GURL& url) override;
  void SetIsLoading(content::Shell* shell, bool loading) override;
  // In TMS this also carries the local KMS preview bounds. Other apps leave it
  // visually empty, but the override must stay: TMA builds with
  // toolkit_views, so content shell's base implementation is the one in
  // //content/shell/browser/shell_platform_delegate_views.cc, and that one does
  //   shell_data_map_[shell].window_widget->widget_delegate()->SetTitle(...)
  // against content::ShellPlatformDelegate's own per-shell map. TMA keeps that
  // state in |shell_data_map_| below instead and never fills the base class's,
  // so inheriting the base version default-inserts an entry, reads a null
  // widget, and crashes on the first page title update. Doing nothing with
  // |title| is the intent outside the TMS internal bridge: TmaFrameView draws
  // no caption text and there is no title bar for a title to appear in. See
  // tma_frame_view.h.
  void SetTitle(content::Shell* shell, const std::u16string& title) override;
  bool DestroyShell(content::Shell* shell) override;

  // content::ShellPlatformDelegate:
  //
  // content shell's Linux build answers this by cancelling immediately
  // (//content/shell/browser/shell_platform_delegate.cc:51), so
  // <input type="file"> did nothing until TMA routed it through
  // ShellFileSelectHelper, which drives ui::SelectFileDialog and therefore
  // the freedesktop portal backend (//ui/shell_dialogs/shell_dialog_linux.cc).
  void RunFileChooser(content::RenderFrameHost* render_frame_host,
                      scoped_refptr<content::FileSelectListener> listener,
                      const blink::mojom::FileChooserParams& params) override;

 private:
  // Per-window state. TMA has one Shell per window, like content shell.
  struct TmaShellData {
    gfx::Size content_size;

    // Owned here rather than through WidgetDelegate::SetOwnedByWidget(),
    // whose pass key is restricted to friends of views::WidgetDelegate. The
    // only requirement is that the delegate outlives its Widget, and this
    // entry is dropped by CleanUp() while the window is being torn down.
    std::unique_ptr<views::WidgetDelegate> widget_delegate;

    // Self-owned Widget, destroyed through CloseNow().
    raw_ptr<views::Widget> window_widget = nullptr;

    // Mirrors the renderer's HTML5 fullscreen onto |window_widget|; see
    // tma_fullscreen.h. Dropped in DestroyShell() before CloseNow() so that
    // it never outlives the widget it points at.
    std::unique_ptr<TmaFullscreenObserver> fullscreen_observer;

#if defined(TMA_ENABLE_KMS_PREVIEW)
    // Overlay source windows are capturable WebContents without a visible
    // application window. Their DMA-BUFs are sent into the shared compositor.
    std::unique_ptr<TmaFrameSinkCapture> overlay_capture;
    std::shared_ptr<TmaOverlayCaptureSettings> overlay_settings;
    bool is_overlay_capture = false;
#endif
  };

  // Process-wide state, created in Initialize().
  struct TmaPlatformData;

  TmaShellData& GetShellData(content::Shell* shell);

  base::flat_map<content::Shell*, TmaShellData> shell_data_map_;
  raw_ptr<content::Shell> main_shell_ = nullptr;
  bool main_window_closed_ = false;
  std::unique_ptr<TmaPlatformData> platform_;
};

}  // namespace tma

#endif  // TMA_BROWSER_TMA_PLATFORM_DELEGATE_H_
