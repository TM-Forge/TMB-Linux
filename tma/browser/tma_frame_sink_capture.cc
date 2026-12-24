// Owner: Time And Time Studio

#include "tma/browser/tma_frame_sink_capture.h"

#include <utility>

#include "base/functional/bind.h"
#include "base/location.h"
#include "base/logging.h"
#include "services/viz/privileged/mojom/compositing/frame_sink_video_capture.mojom.h"
#include "content/browser/renderer_host/render_widget_host_view_base.h"
#include "media/base/video_types.h"
#include "media/capture/mojom/video_capture_buffer.mojom.h"
#include "mojo/public/cpp/bindings/remote.h"
#include "ui/gfx/gpu_memory_buffer_handle.h"
#include "ui/gfx/native_pixmap_handle.h"

namespace tma {
namespace {

constexpr uint32_t FourCC(char a, char b, char c, char d) {
  return static_cast<uint32_t>(a) | (static_cast<uint32_t>(b) << 8) |
         (static_cast<uint32_t>(c) << 16) | (static_cast<uint32_t>(d) << 24);
}

// PIXEL_FORMAT_ARGB maps to SharedImage BGRA on Linux/Ozone.
constexpr uint32_t kDrmFormatArgb8888 = FourCC('A', 'R', '2', '4');

} // namespace

TmaFrameSinkFrameLease::TmaFrameSinkFrameLease(base::OnceClosure release)
    : release_(std::move(release)) {}

TmaFrameSinkFrameLease::~TmaFrameSinkFrameLease() { Release(); }

void TmaFrameSinkFrameLease::Release() {
  if (release_) {
    std::move(release_).Run();
  }
}

TmaFrameSinkCapture::TmaFrameSinkCapture() = default;

TmaFrameSinkCapture::~TmaFrameSinkCapture() { Stop(); }

bool TmaFrameSinkCapture::Start(content::RenderWidgetHostViewBase *view,
                                const gfx::Size &size, int fps,
                                FrameCallback callback) {
  Stop();
  if (!view || size.width() < 16 || size.height() < 16 || size.width() > 1920 ||
      size.height() > 1080 || (fps != 30 && fps != 60) || callback.is_null()) {
    return false;
  }

  capturer_ = view->CreateVideoCapturer();
  if (!capturer_) {
    return false;
  }
  callback_ = std::move(callback);
  fps_ = fps;
  capturer_->SetFormat(media::PIXEL_FORMAT_ARGB);
  capturer_->SetMinCapturePeriod(base::Seconds(1) / fps_);
  capturer_->SetMinSizeChangePeriod(base::TimeDelta());
  capturer_->SetResolutionConstraints(size, size, true);
  capturer_->SetAutoThrottlingEnabled(false);
  capturer_->SetAnimationFpsLockIn(false, 0.0f);
  capturer_->Start(
      this,
      viz::mojom::BufferFormatPreference::kPreferSharedImageWithNativeHandle);
  delivery_timer_.Start(FROM_HERE, base::Seconds(1) / fps_, this,
                        &TmaFrameSinkCapture::DeliverLatestFrame);
  return true;
}

void TmaFrameSinkCapture::Stop() {
  delivery_timer_.Stop();
  if (latest_frame_ && latest_frame_->lease)
    latest_frame_->lease->Release();
  latest_frame_.reset();
  callback_.Reset();
  fps_ = 0;
  if (capturer_) {
    capturer_->StopAndResetConsumer();
    capturer_.reset();
  }
}

void TmaFrameSinkCapture::SetFps(int fps) {
  if (!capturer_ || (fps != 30 && fps != 60) || fps_ == fps) {
    return;
  }
  fps_ = fps;
  capturer_->SetMinCapturePeriod(base::Seconds(1) / fps_);
  delivery_timer_.Start(FROM_HERE, base::Seconds(1) / fps_, this,
                        &TmaFrameSinkCapture::DeliverLatestFrame);
}

void TmaFrameSinkCapture::SetSize(const gfx::Size& size) {
  if (!capturer_ || size.width() < 16 || size.height() < 16 ||
      size.width() > 1920 || size.height() > 1080) return;
  if (latest_frame_ && latest_frame_->lease) latest_frame_->lease->Release();
  latest_frame_.reset();
  capturer_->SetResolutionConstraints(size, size, true);
}

void TmaFrameSinkCapture::OnFrameCaptured(
    media::mojom::VideoBufferHandlePtr data,
    media::mojom::VideoFrameInfoPtr info, const gfx::Rect &content_rect,
    mojo::PendingRemote<viz::mojom::FrameSinkVideoConsumerFrameCallbacks>
        callbacks) {
  mojo::Remote<viz::mojom::FrameSinkVideoConsumerFrameCallbacks> done(
      std::move(callbacks));
  if (!data || !info || !data->is_gpu_memory_buffer_handle() ||
      info->pixel_format != media::PIXEL_FORMAT_ARGB) {
    done->Done();
    return;
  }

  gfx::GpuMemoryBufferHandle buffer =
      std::move(data->get_gpu_memory_buffer_handle());
  if (buffer.type != gfx::NATIVE_PIXMAP || info->coded_size.IsEmpty() ||
      content_rect.IsEmpty() || content_rect.width() > 1920 ||
      content_rect.height() > 1080) {
    done->Done();
    return;
  }

  gfx::NativePixmapHandle native_handle =
      gfx::CloneHandleForIPC(buffer.native_pixmap_handle());
  if (native_handle.planes.empty() || native_handle.planes.size() > 4) {
    done->Done();
    return;
  }

  base::TimeTicks capture_time = base::TimeTicks::Now();
  if (info->metadata.capture_begin_time.has_value()) {
    capture_time = *info->metadata.capture_begin_time;
  }
  auto lease = std::make_unique<TmaFrameSinkFrameLease>(base::BindOnce(
      [](mojo::Remote<viz::mojom::FrameSinkVideoConsumerFrameCallbacks>
             frame_done) {
        if (frame_done) {
          frame_done->Done();
        }
      },
      std::move(done)));
  if (latest_frame_ && latest_frame_->lease)
    latest_frame_->lease->Release();
  latest_frame_ = CapturedFrame{std::move(native_handle), info->coded_size,
                                content_rect, capture_time, std::move(lease)};
}

void TmaFrameSinkCapture::DeliverLatestFrame() {
  if (!latest_frame_ || callback_.is_null()) {
    return;
  }
  CapturedFrame frame = std::move(*latest_frame_);
  latest_frame_.reset();
  callback_.Run(std::move(frame.handle), frame.size, frame.content_rect,
                kDrmFormatArgb8888, frame.capture_time, std::move(frame.lease));
}

void TmaFrameSinkCapture::OnNewCaptureVersion(
    const media::CaptureVersion &capture_version) {
  // Frames carry the capture version implicitly. No state transition is
  // needed here; the callback remains implemented to satisfy the Viz API.
  (void)capture_version;
}

void TmaFrameSinkCapture::OnFrameWithEmptyRegionCapture() {
  if (latest_frame_ && latest_frame_->lease)
    latest_frame_->lease->Release();
  latest_frame_.reset();
}

void TmaFrameSinkCapture::OnStopped() {
  delivery_timer_.Stop();
  if (latest_frame_ && latest_frame_->lease)
    latest_frame_->lease->Release();
  latest_frame_.reset();
}

void TmaFrameSinkCapture::OnLog(const std::string &message) {
  VLOG(1) << "TMS FrameSink capture: " << message;
}

} // namespace tma
