#ifndef TMA_BROWSER_TMA_OVERLAY_GEOMETRY_H_
#define TMA_BROWSER_TMA_OVERLAY_GEOMETRY_H_
#include <cstdint>

namespace tma {
struct OverlayCrop { int left = 0, top = 0, right = 0, bottom = 0; };
struct OverlayRectangle { int x, y, width, height; };

// Crop amounts are basis points of the original source/destination, matching
// the editor's normalized crop fractions. Clip both rectangles together so
// cropping never stretches the remaining image into its old full rectangle.
inline bool CropOverlayGeometry(const OverlayRectangle& source,
                                const OverlayRectangle& destination,
                                const OverlayCrop& crop,
                                OverlayRectangle* cropped_source,
                                OverlayRectangle* cropped_destination) {
  if (!cropped_source || !cropped_destination || source.x < 0 || source.y < 0 || source.x > 16384 || source.y > 16384 ||
      source.width <= 0 || source.height <= 0 || destination.width <= 0 || destination.height <= 0 ||
      source.width > 16384 || source.height > 16384 || destination.width > 16384 || destination.height > 16384 ||
      destination.x < -16384 || destination.x > 16384 || destination.y < -16384 || destination.y > 16384 ||
      crop.left < 0 || crop.top < 0 || crop.right < 0 || crop.bottom < 0 ||
      crop.left >= 10000 || crop.top >= 10000 || crop.right >= 10000 || crop.bottom >= 10000 ||
      crop.left + crop.right >= 10000 || crop.top + crop.bottom >= 10000) return false;
  auto trim = [&crop](const OverlayRectangle& input) {
    auto scale = [](int dimension, int value) { return static_cast<int>((int64_t{dimension} * value + 5000) / 10000); };
    const int left = scale(input.width, crop.left), top = scale(input.height, crop.top);
    const int right = scale(input.width, crop.right), bottom = scale(input.height, crop.bottom);
    return OverlayRectangle{input.x + left, input.y + top,
                            input.width - left - right, input.height - top - bottom};
  };
  *cropped_source = trim(source); *cropped_destination = trim(destination);
  return cropped_source->width > 0 && cropped_source->height > 0 &&
      cropped_destination->x >= 0 && cropped_destination->y >= 0 &&
      cropped_destination->width > 0 && cropped_destination->height > 0;
}
}  // namespace tma
#endif
