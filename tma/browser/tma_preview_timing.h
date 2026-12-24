#ifndef TMA_BROWSER_TMA_PREVIEW_TIMING_H_
#define TMA_BROWSER_TMA_PREVIEW_TIMING_H_
#include <cstdint>
namespace tma {
inline constexpr uint64_t kPreviewStaleAfterNs = 250000000u;
inline bool PreviewFrameIsFresh(uint64_t timestamp, uint64_t now) {
  return timestamp && timestamp <= now && now - timestamp <= kPreviewStaleAfterNs;
}
inline bool PreviewFrameMustClear(uint64_t last, uint64_t now) {
  return last && (now < last || now - last > kPreviewStaleAfterNs);
}
} // namespace tma
#endif
