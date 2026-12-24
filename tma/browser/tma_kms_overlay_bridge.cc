// Owner: Time And Time Studio

#include "tma/browser/tma_kms_overlay_bridge.h"

#include <algorithm>
#include <array>
#include <cerrno>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <limits>

#include <fcntl.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include "base/location.h"
#include "base/containers/span.h"
#include "base/strings/stringprintf.h"

namespace tma {
namespace {

constexpr uint32_t kAbiVersion = 1;
constexpr uint32_t kSet = 1;
constexpr uint32_t kClear = 2;
constexpr uint32_t kDrmRotate0 = 1;
constexpr uint32_t kTmsOverlayPlaneType = 0x544d5300u;
constexpr size_t kMaxPlanes = 4;

// Wire-compatible with tms_kms_plane in App/TMS/src/kms/protocol.h. Keep this
// mirror local so Chromium's TMA build does not depend on the app source tree.
struct OverlayWirePlane {
  uint32_t plane_id, plane_type, format, width, height;
  uint32_t modifier_hi, modifier_lo, rotation, color_encoding, color_range;
  uint32_t fd_count, pitches[4], offsets[4];
  uint32_t src_x, src_y, src_w, src_h;
  int32_t dst_x, dst_y;
  uint32_t dst_w, dst_h;
  uint64_t alpha, alpha_max;
  int64_t zpos;
};

struct OverlayFrameMessage {
  char magic[4];
  uint32_t version, opcode, layer_id, fd_count;
  OverlayWirePlane plane;
  uint64_t monotonic_ns;
};

struct OverlayFrameAck {
  char magic[4];
  uint32_t version, layer_id, status;
  uint64_t monotonic_ns;
};

static_assert(sizeof(OverlayWirePlane) == 136);
static_assert(sizeof(OverlayFrameMessage) == 168);
static_assert(sizeof(OverlayFrameAck) == 24);

uint64_t MonotonicNs(base::TimeTicks time) {
  const int64_t value = time.since_origin().InNanoseconds();
  return value > 0 ? static_cast<uint64_t>(value) : 1;
}

} // namespace

TmaKmsOverlayBridge::TmaKmsOverlayBridge() {
  ack_timer_.Start(FROM_HERE, base::Milliseconds(8), this,
                   &TmaKmsOverlayBridge::PollAcks);
}

TmaKmsOverlayBridge::~TmaKmsOverlayBridge() { Close(); }

bool TmaKmsOverlayBridge::Connect() {
  if (socket_fd_ >= 0)
    return true;
  const char *runtime_dir = std::getenv("XDG_RUNTIME_DIR");
  if (!runtime_dir || runtime_dir[0] != '/')
    return false;
  sockaddr_un address{};
  address.sun_family = AF_UNIX;
  const std::string socket_path = base::StringPrintf(
      "%s/tms-kms-overlay-%u.sock", runtime_dir, static_cast<unsigned>(getuid()));
  if (socket_path.empty() || socket_path.size() >= sizeof(address.sun_path))
    return false;
  base::span(address.sun_path).copy_prefix_from(base::span(socket_path));
  socket_fd_ =
      socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
  if (socket_fd_ < 0)
    return false;
  if (connect(socket_fd_, reinterpret_cast<sockaddr *>(&address),
              sizeof(address)) != 0) {
    close(socket_fd_);
    socket_fd_ = -1;
    return false;
  }
  return true;
}

void TmaKmsOverlayBridge::PollAcks() {
  if (socket_fd_ < 0)
    return;
  for (;;) {
    OverlayFrameAck ack{};
    const ssize_t received = recv(socket_fd_, &ack, sizeof(ack), MSG_DONTWAIT);
    if (received < 0 &&
        (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR))
      return;
    if (received != static_cast<ssize_t>(sizeof(ack)) ||
        base::span(ack.magic) != base::span_from_cstring("TMSA") || ack.version != kAbiVersion ||
        ack.layer_id >= pending_.size()) {
      Close();
      return;
    }
    PendingLease &pending = pending_[ack.layer_id];
    if (pending.lease && pending.monotonic_ns == ack.monotonic_ns)
      pending = PendingLease();
  }
}

bool TmaKmsOverlayBridge::Publish(
    uint32_t layer_id, gfx::NativePixmapHandle handle, const gfx::Size &size,
    const gfx::Rect &content_rect, uint32_t format,
    const gfx::Rect &destination, float opacity, base::TimeTicks capture_time,
    std::unique_ptr<TmaFrameSinkFrameLease> lease) {
  PollAcks();
  if (layer_id >= pending_.size() || !lease || size.IsEmpty() ||
      size.width() > 8192 || size.height() > 8192 || content_rect.IsEmpty() ||
      destination.IsEmpty() || content_rect.x() < 0 || content_rect.y() < 0 ||
      content_rect.right() > size.width() ||
      content_rect.bottom() > size.height() || !format ||
      destination.width() > 8192 || destination.height() > 8192 ||
      handle.planes.empty() || handle.planes.size() > kMaxPlanes ||
      !std::isfinite(opacity) || opacity < 0.f || opacity > 1.f ||
      pending_[layer_id].lease || !Connect())
    return false;

  OverlayFrameMessage message{};
  base::span(message.magic).copy_from(base::span_from_cstring("TMSO"));
  message.version = kAbiVersion;
  message.opcode = kSet;
  message.layer_id = layer_id;
  message.fd_count = static_cast<uint32_t>(handle.planes.size());
  message.plane.format = format;
  message.plane.plane_id = layer_id;
  message.plane.plane_type = kTmsOverlayPlaneType | layer_id;
  message.plane.width = static_cast<uint32_t>(size.width());
  message.plane.height = static_cast<uint32_t>(size.height());
  message.plane.modifier_hi = static_cast<uint32_t>(handle.modifier >> 32);
  message.plane.modifier_lo = static_cast<uint32_t>(handle.modifier);
  message.plane.rotation = kDrmRotate0;
  message.plane.fd_count = message.fd_count;
  message.plane.src_x = static_cast<uint32_t>(content_rect.x()) << 16;
  message.plane.src_y = static_cast<uint32_t>(content_rect.y()) << 16;
  message.plane.src_w = static_cast<uint32_t>(content_rect.width()) << 16;
  message.plane.src_h = static_cast<uint32_t>(content_rect.height()) << 16;
  message.plane.dst_x = destination.x();
  message.plane.dst_y = destination.y();
  message.plane.dst_w = static_cast<uint32_t>(destination.width());
  message.plane.dst_h = static_cast<uint32_t>(destination.height());
  message.plane.alpha = static_cast<uint64_t>(std::lround(opacity * 10000));
  message.plane.alpha_max = 10000;
  message.monotonic_ns = MonotonicNs(capture_time);

  std::array<int, kMaxPlanes> descriptors{};
  for (size_t i = 0; i < handle.planes.size(); ++i) {
    const auto &plane = handle.planes[i];
    if (!plane.fd.is_valid() || plane.stride == 0 ||
        plane.offset > std::numeric_limits<uint32_t>::max())
      return false;
    base::span(message.plane.pitches)[i] = static_cast<uint32_t>(plane.stride);
    base::span(message.plane.offsets)[i] = static_cast<uint32_t>(plane.offset);
    descriptors[i] = plane.fd.get();
  }

  iovec iov{&message, sizeof(message)};
  char control[CMSG_SPACE(sizeof(int) * kMaxPlanes)]{};
  msghdr packet{};
  packet.msg_iov = &iov;
  packet.msg_iovlen = 1;
  packet.msg_control = control;
  packet.msg_controllen = CMSG_SPACE(sizeof(int) * handle.planes.size());
  cmsghdr *cmsg = CMSG_FIRSTHDR(&packet);
  cmsg->cmsg_level = SOL_SOCKET;
  cmsg->cmsg_type = SCM_RIGHTS;
  cmsg->cmsg_len = CMSG_LEN(sizeof(int) * handle.planes.size());
  base::as_writable_byte_span(control)
      .subspan(CMSG_LEN(0), sizeof(int) * handle.planes.size())
      .copy_from(base::as_byte_span(descriptors).first(sizeof(int) * handle.planes.size()));
  const ssize_t sent =
      sendmsg(socket_fd_, &packet, MSG_DONTWAIT | MSG_NOSIGNAL);
  if (sent != static_cast<ssize_t>(sizeof(message))) {
    if (sent < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR))
      return false;
    Close();
    return false;
  }
  pending_[layer_id].monotonic_ns = message.monotonic_ns;
  pending_[layer_id].lease = std::move(lease);
  return true;
}

void TmaKmsOverlayBridge::Clear(uint32_t layer_id) {
  PollAcks();
  if (layer_id >= pending_.size() || !Connect())
    return;
  OverlayFrameMessage message{};
  base::span(message.magic).copy_from(base::span_from_cstring("TMSO"));
  message.version = kAbiVersion;
  message.opcode = kClear;
  message.layer_id = layer_id;
  message.monotonic_ns = MonotonicNs(base::TimeTicks::Now());
  const ssize_t sent =
      send(socket_fd_, &message, sizeof(message), MSG_DONTWAIT | MSG_NOSIGNAL);
  if (sent == static_cast<ssize_t>(sizeof(message)) && pending_[layer_id].lease)
    pending_[layer_id].monotonic_ns = message.monotonic_ns;
  else if (sent < 0 && errno != EAGAIN && errno != EWOULDBLOCK &&
           errno != EINTR)
    Close();
}

void TmaKmsOverlayBridge::Close() {
  if (socket_fd_ >= 0)
    close(socket_fd_);
  socket_fd_ = -1;
  for (PendingLease &pending : pending_)
    pending = PendingLease();
}

} // namespace tma
