// Owner: Time And Time Studio

#ifndef TMA_BROWSER_TMA_KMS_OVERLAY_BRIDGE_H_
#define TMA_BROWSER_TMA_KMS_OVERLAY_BRIDGE_H_

#include <array>
#include <cstdint>
#include <memory>

#include "base/time/time.h"
#include "base/timer/timer.h"
#include "tma/browser/tma_frame_sink_capture.h"
#include "ui/gfx/geometry/rect.h"
#include "ui/gfx/geometry/size.h"
#include "ui/gfx/native_pixmap_handle.h"

namespace tma {

// Sends FrameSink-owned GPU buffers to TMS's DRM/KMS compositor. A frame
// lease remains alive until the compositor confirms its GPU read is complete.
class TmaKmsOverlayBridge final {
public:
  TmaKmsOverlayBridge();
  TmaKmsOverlayBridge(const TmaKmsOverlayBridge &) = delete;
  TmaKmsOverlayBridge &operator=(const TmaKmsOverlayBridge &) = delete;
  ~TmaKmsOverlayBridge();

  bool Publish(uint32_t layer_id, gfx::NativePixmapHandle handle,
               const gfx::Size &size, const gfx::Rect &content_rect,
               uint32_t format, const gfx::Rect &destination, float opacity,
               base::TimeTicks capture_time,
               std::unique_ptr<TmaFrameSinkFrameLease> lease);
  void Clear(uint32_t layer_id);
  void Close();

private:
  struct PendingLease {
    uint64_t monotonic_ns = 0;
    std::unique_ptr<TmaFrameSinkFrameLease> lease;
  };

  bool Connect();
  void PollAcks();
  int socket_fd_ = -1;
  std::array<PendingLease, 4> pending_;
  base::RepeatingTimer ack_timer_;
};

} // namespace tma

#endif // TMA_BROWSER_TMA_KMS_OVERLAY_BRIDGE_H_
