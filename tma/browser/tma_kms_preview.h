// Owner: Time And Time Studio
// Native GPU preview surface used only by the TMS TMA build.

#ifndef TMA_BROWSER_TMA_KMS_PREVIEW_H_
#define TMA_BROWSER_TMA_KMS_PREVIEW_H_

#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <optional>

#include "base/files/scoped_file.h"
#include "base/memory/scoped_refptr.h"
#include "base/threading/thread.h"
#include "base/timer/timer.h"
#include "components/viz/common/resources/shared_image_format.h"
#include "components/viz/common/resources/transferable_resource.h"
#include "gpu/command_buffer/client/shared_image_interface.h"
#include "ui/compositor/layer_with_external_texture.h"
#include "ui/gfx/geometry/rect.h"
#include "ui/gfx/geometry/size.h"
#include "ui/gfx/gpu_memory_buffer_handle.h"

namespace ui {
class Layer;
}

namespace tma {

// Displays an imported DMA-BUF in the Views compositor without mapping pixels
// into CPU memory. The caller owns capture/IPC and supplies one complete GPU
// frame at a time.
class TmaKmsPreview {
public:
  explicit TmaKmsPreview(ui::Layer *parent_layer);
  TmaKmsPreview(const TmaKmsPreview &) = delete;
  TmaKmsPreview &operator=(const TmaKmsPreview &) = delete;
  ~TmaKmsPreview();

  void SetBounds(const gfx::Rect &bounds);
  void Clear();

  // `handle` must be a native pixmap handle backed by the supplied DMA-BUFs.
  // The shared image is GPU/display-read only and is released after Viz returns
  // the texture resource.
  void SetFrame(gfx::GpuMemoryBufferHandle handle, const gfx::Size &size,
                viz::SharedImageFormat format, base::ScopedFD ack_fd,
                uint64_t monotonic_ns);

private:
  void ReadFrames();
  void PresentLatestFrame();

  struct PendingFrame {
    gfx::GpuMemoryBufferHandle handle;
    gfx::Size size;
    viz::SharedImageFormat format;
    base::ScopedFD ack_fd;
    uint64_t monotonic_ns;
  };

  scoped_refptr<gpu::SharedImageInterface> shared_images_;
  std::unique_ptr<ui::LayerWithExternalTexture> layer_;
  int listener_fd_ = -1;
  std::atomic<bool> stopping_{false};
  base::Thread receiver_thread_{"TMS KMS preview receiver"};
  std::mutex pending_mutex_;
  std::optional<PendingFrame> pending_frame_;
  bool stream_reset_pending_ = false; // protected by pending_mutex_
  bool bounds_enabled_ = false; // UI thread only
  uint64_t last_frame_ns_ = 0; // UI thread only
  base::RepeatingTimer frame_timer_;
  // Presentation feedback can pause while minimized; bound callbacks/ACK FDs.
  std::shared_ptr<std::atomic<unsigned>> presentation_requests_ =
      std::make_shared<std::atomic<unsigned>>(0);
};

} // namespace tma

#endif // TMA_BROWSER_TMA_KMS_PREVIEW_H_
