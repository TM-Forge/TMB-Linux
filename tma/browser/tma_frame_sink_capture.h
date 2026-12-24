// Owner: Time And Time Studio

#ifndef TMA_BROWSER_TMA_FRAME_SINK_CAPTURE_H_
#define TMA_BROWSER_TMA_FRAME_SINK_CAPTURE_H_

#include <cstdint>
#include <memory>
#include <optional>
#include <string>

#include "base/functional/callback.h"
#include "base/time/time.h"
#include "base/timer/timer.h"
#include "components/viz/host/client_frame_sink_video_capturer.h"
#include "services/viz/privileged/mojom/compositing/frame_sink_video_capture.mojom.h"
#include "media/capture/mojom/video_capture_buffer.mojom.h"
#include "media/capture/mojom/video_capture_types.mojom.h"
#include "media/capture/video_capture_types.h"
#include "mojo/public/cpp/bindings/pending_remote.h"
#include "ui/gfx/geometry/rect.h"
#include "ui/gfx/geometry/size.h"
#include "ui/gfx/native_pixmap_handle.h"

namespace content {
class RenderWidgetHostViewBase;
} // namespace content

namespace tma {

// The Viz buffer stays leased until the consumer finishes importing or
// copying its DMA-BUF. Destroying the lease also releases it.
class TmaFrameSinkFrameLease final {
public:
  explicit TmaFrameSinkFrameLease(base::OnceClosure release);
  TmaFrameSinkFrameLease(const TmaFrameSinkFrameLease &) = delete;
  TmaFrameSinkFrameLease &operator=(const TmaFrameSinkFrameLease &) = delete;
  ~TmaFrameSinkFrameLease();

  void Release();

private:
  base::OnceClosure release_;
};

// Captures a WebContents frame as a native DMA-BUF handle. It requests an
// exportable shared image, never maps pixels into CPU memory, and retains only
// the newest frame while the consumer is busy.
class TmaFrameSinkCapture final : private viz::mojom::FrameSinkVideoConsumer {
public:
  using FrameCallback = base::RepeatingCallback<void(
      gfx::NativePixmapHandle, const gfx::Size &, const gfx::Rect &, uint32_t,
      base::TimeTicks, std::unique_ptr<TmaFrameSinkFrameLease>)>;

  TmaFrameSinkCapture();
  TmaFrameSinkCapture(const TmaFrameSinkCapture &) = delete;
  TmaFrameSinkCapture &operator=(const TmaFrameSinkCapture &) = delete;
  ~TmaFrameSinkCapture() override;

  bool Start(content::RenderWidgetHostViewBase *view, const gfx::Size &size,
             int fps, FrameCallback callback);
  void SetFps(int fps);
  void SetSize(const gfx::Size& size);
  void Stop();

private:
  struct CapturedFrame {
    gfx::NativePixmapHandle handle;
    gfx::Size size;
    gfx::Rect content_rect;
    base::TimeTicks capture_time;
    std::unique_ptr<TmaFrameSinkFrameLease> lease;
  };

  void DeliverLatestFrame();

  void OnFrameCaptured(
      media::mojom::VideoBufferHandlePtr data,
      media::mojom::VideoFrameInfoPtr info, const gfx::Rect &content_rect,
      mojo::PendingRemote<viz::mojom::FrameSinkVideoConsumerFrameCallbacks>
          callbacks) override;
  void
  OnNewCaptureVersion(const media::CaptureVersion &capture_version) override;
  void OnFrameWithEmptyRegionCapture() override;
  void OnStopped() override;
  void OnLog(const std::string &message) override;

  std::unique_ptr<viz::ClientFrameSinkVideoCapturer> capturer_;
  FrameCallback callback_;
  std::optional<CapturedFrame> latest_frame_;
  base::RepeatingTimer delivery_timer_;
  int fps_ = 0;
};

} // namespace tma

#endif // TMA_BROWSER_TMA_FRAME_SINK_CAPTURE_H_
