// Owner: Time And Time Studio

#include "tma/browser/tma_kms_preview.h"
#include "tma/browser/tma_preview_timing.h"

#include <fcntl.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#include <cerrno>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <utility>

#include "base/files/scoped_file.h"
#include "base/containers/span.h"
#include "base/compiler_specific.h"
#include "base/strings/stringprintf.h"
#include "base/functional/bind.h"
#include "base/location.h"
#include "base/time/time.h"
#include "content/browser/gpu/browser_gpu_channel_host_factory.h"
#include "gpu/command_buffer/client/client_shared_image.h"
#include "gpu/command_buffer/common/shared_image_info.h"
#include "gpu/command_buffer/common/shared_image_usage.h"
#include "ui/compositor/layer.h"
#include "ui/compositor/compositor.h"
#include "ui/gfx/color_space.h"
#include "ui/gfx/presentation_feedback.h"
#include "ui/gfx/native_pixmap_handle.h"

namespace tma {
namespace {

constexpr uint32_t FourCC(char a, char b, char c, char d) {
  return static_cast<uint32_t>(a) | (static_cast<uint32_t>(b) << 8) |
         (static_cast<uint32_t>(c) << 16) | (static_cast<uint32_t>(d) << 24);
}
constexpr uint32_t kDrmFormatAbgr8888 = FourCC('A', 'B', '2', '4');
constexpr uint32_t kDrmFormatArgb8888 = FourCC('A', 'R', '2', '4');

// Keep this layout in sync with preview_frame_message in tms-kms-media.c.
struct PreviewFrameMessage {
  char magic[4];
  uint32_t version;
  uint32_t width, height, fourcc, pitch, offset;
  uint64_t modifier, monotonic_ns;
};
static_assert(sizeof(PreviewFrameMessage) == 48);

struct PreviewFrameAck {
  char magic[4];
  uint32_t version;
  uint32_t status;
  uint64_t monotonic_ns;
};
static_assert(sizeof(PreviewFrameAck) == 24);

void SendPreviewAck(base::ScopedFD fd, uint64_t monotonic_ns, uint32_t status) {
  if (!fd.is_valid())
    return;
  PreviewFrameAck ack{};
  base::span(ack.magic).copy_from(base::span_from_cstring("TMGA"));
  ack.version = 2;
  ack.status = status;
  ack.monotonic_ns = monotonic_ns;
  send(fd.get(), &ack, sizeof(ack), MSG_DONTWAIT | MSG_NOSIGNAL);
}

bool MakeSocketPath(base::span<char> path) {
  const char *runtime_dir = std::getenv("XDG_RUNTIME_DIR");
  if (!runtime_dir || runtime_dir[0] != '/') {
    return false;
  }
  const std::string socket_path = base::StringPrintf(
      "%s/tms-kms-preview-%u.sock", runtime_dir, static_cast<unsigned>(getuid()));
  if (socket_path.empty() || socket_path.size() >= path.size()) return false;
  path.copy_prefix_from(base::span(socket_path));
  path[socket_path.size()] = '\0';
  return true;
}

int CreatePreviewListener() {
  char path[sizeof(((sockaddr_un *)nullptr)->sun_path)] = {};
  if (!MakeSocketPath(base::span(path))) {
    return -1;
  }
  struct stat runtime_stat{};
  const char *runtime_dir = std::getenv("XDG_RUNTIME_DIR");
  if (stat(runtime_dir, &runtime_stat) != 0 || !S_ISDIR(runtime_stat.st_mode) ||
      runtime_stat.st_uid != getuid() || (runtime_stat.st_mode & 0077) != 0) {
    return -1;
  }
  int fd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
  if (fd < 0) {
    return -1;
  }
  sockaddr_un address{};
  address.sun_family = AF_UNIX;
  base::span(address.sun_path).copy_from(base::span(path));
  if (bind(fd, reinterpret_cast<sockaddr *>(&address), sizeof(address)) != 0) {
    if (errno != EADDRINUSE) {
      close(fd);
      return -1;
    }
    struct stat stale_stat{};
    if (lstat(path, &stale_stat) != 0 || !S_ISSOCK(stale_stat.st_mode) ||
        stale_stat.st_uid != getuid()) {
      close(fd);
      return -1;
    }
    int probe = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    if (probe < 0) {
      close(fd);
      return -1;
    }
    const int connected =
        connect(probe, reinterpret_cast<sockaddr *>(&address), sizeof(address));
    const int probe_error = errno;
    close(probe);
    if (connected == 0 || probe_error != ECONNREFUSED || unlink(path) != 0 ||
        bind(fd, reinterpret_cast<sockaddr *>(&address), sizeof(address)) !=
            0) {
      close(fd);
      return -1;
    }
  }
  if (chmod(path, 0600) != 0 || listen(fd, 1) != 0) {
    close(fd);
    unlink(path);
    return -1;
  }
  return fd;
}

bool ReceiveFrame(int fd, PreviewFrameMessage *frame, base::ScopedFD *dma_buf) {
  char control[CMSG_SPACE(sizeof(int))] = {};
  iovec iov{frame, sizeof(*frame)};
  msghdr message{};
  message.msg_iov = &iov;
  message.msg_iovlen = 1;
  message.msg_control = control;
  message.msg_controllen = sizeof(control);
  const ssize_t received = recvmsg(fd, &message, MSG_CMSG_CLOEXEC);
  int received_fd = -1;
  for (cmsghdr *cmsg = CMSG_FIRSTHDR(&message); cmsg;
       cmsg = CMSG_NXTHDR(&message, cmsg)) {
    if (cmsg->cmsg_level != SOL_SOCKET || cmsg->cmsg_type != SCM_RIGHTS ||
        cmsg->cmsg_len < CMSG_LEN(sizeof(int))) {
      continue;
    }
    const size_t fd_bytes = cmsg->cmsg_len - CMSG_LEN(0);
    const size_t fd_count = fd_bytes / sizeof(int);
    // SAFETY: recvmsg's kernel-generated SCM_RIGHTS payload is bounded by
    // msg_controllen and the supplied control array. fd_count is its byte
    // length divided by sizeof(int); no pointer is supplied by the peer.
    const auto descriptors = UNSAFE_BUFFERS(base::span(
        reinterpret_cast<const int *>(CMSG_DATA(cmsg)), fd_count));
    for (size_t index = 0; index < fd_count; ++index) {
      if (received_fd < 0 && index == 0) {
        received_fd = descriptors[index];
      } else {
        close(descriptors[index]);
      }
    }
  }
  if (received != static_cast<ssize_t>(sizeof(*frame)) ||
      (message.msg_flags & (MSG_TRUNC | MSG_CTRUNC)) != 0 || received_fd < 0) {
    if (received_fd >= 0) {
      close(received_fd);
    }
    return false;
  }
  *dma_buf = base::ScopedFD(received_fd);
  struct stat object{};
  if (fstat(received_fd, &object) != 0 || object.st_size <= 0 ||
      static_cast<uint64_t>(object.st_size) > 512u * 1024u * 1024u ||
      static_cast<uint64_t>(frame->offset) + static_cast<uint64_t>(frame->pitch) * frame->height >
          static_cast<uint64_t>(object.st_size)) return false;
  return base::span(frame->magic) == base::span_from_cstring("TMGP") && frame->version == 2 &&
         frame->width > 0 && frame->height > 0 && frame->width <= 8192 &&
         frame->height <= 8192 && frame->pitch >= frame->width * 4u &&
         static_cast<uint64_t>(frame->pitch) * frame->height <=
             512u * 1024u * 1024u &&
         (frame->fourcc == kDrmFormatAbgr8888 ||
          frame->fourcc == kDrmFormatArgb8888);
}

} // namespace

TmaKmsPreview::TmaKmsPreview(ui::Layer *parent_layer)
    : layer_(std::make_unique<ui::LayerWithExternalTexture>()) {
  if (auto *factory = content::BrowserGpuChannelHostFactory::instance()) {
    if (auto channel = factory->EstablishGpuChannelSync()) {
      shared_images_ = channel->CreateClientSharedImageInterface();
    }
  }
  layer_->SetFillsBoundsOpaquely(false);
  layer_->SetVisible(false);
  parent_layer->Add(layer_.get());
  // TMS exposes a transparent preview aperture. Keep HTML editor outlines,
  // crop handles and menus above the composed pixels, never above the UI.
  parent_layer->StackAtBottom(layer_.get());
  listener_fd_ = CreatePreviewListener();
  if (listener_fd_ >= 0 && receiver_thread_.Start()) {
    receiver_thread_.task_runner()->PostTask(
        FROM_HERE,
        base::BindOnce(&TmaKmsPreview::ReadFrames, base::Unretained(this)));
  }
  frame_timer_.Start(FROM_HERE, base::Milliseconds(16), this,
                     &TmaKmsPreview::PresentLatestFrame);
}

TmaKmsPreview::~TmaKmsPreview() {
  frame_timer_.Stop();
  stopping_.store(true);
  const bool owns_socket = listener_fd_ >= 0;
  if (listener_fd_ >= 0) {
    shutdown(listener_fd_, SHUT_RDWR);
  }
  if (receiver_thread_.IsRunning()) {
    receiver_thread_.Stop();
  }
  if (listener_fd_ >= 0) {
    close(listener_fd_);
  }
  char path[sizeof(((sockaddr_un *)nullptr)->sun_path)] = {};
  if (owns_socket && MakeSocketPath(base::span(path))) {
    unlink(path);
  }
  Clear();
  if (layer_->parent()) {
    layer_->parent()->Remove(layer_.get());
  }
}

void TmaKmsPreview::SetBounds(const gfx::Rect &bounds) {
  layer_->SetBounds(bounds);
  bounds_enabled_ = !bounds.IsEmpty();
  if (bounds.IsEmpty()) {
    Clear();
    return;
  }
  layer_->SetVisible(true);
}

void TmaKmsPreview::Clear() {
  std::optional<PendingFrame> pending;
  {
    std::lock_guard<std::mutex> lock(pending_mutex_);
    pending = std::move(pending_frame_);
    pending_frame_.reset();
  }
  if (pending) {
    SendPreviewAck(std::move(pending->ack_fd), pending->monotonic_ns, 1);
  }
  layer_->ClearTexture();
  layer_->SetVisible(false);
  last_frame_ns_ = 0;
}

void TmaKmsPreview::ReadFrames() {
  while (!stopping_.load()) {
    pollfd listener{listener_fd_, POLLIN, 0};
    const int ready = poll(&listener, 1, 250);
    if (ready <= 0) {
      continue;
    }
    int client = accept(listener_fd_, nullptr, nullptr);
    if (client < 0) {
      continue;
    }
    const int flags = fcntl(client, F_GETFL, 0);
    if (flags >= 0) {
      fcntl(client, F_SETFL, flags | O_NONBLOCK);
    }
    fcntl(client, F_SETFD, FD_CLOEXEC);
    ucred credentials{};
    socklen_t credentials_size = sizeof(credentials);
    const bool trusted = getsockopt(client, SOL_SOCKET, SO_PEERCRED,
                                    &credentials, &credentials_size) == 0 &&
                         credentials.uid == getuid();
    while (trusted && !stopping_.load()) {
      pollfd frame_event{client, POLLIN, 0};
      const int frame_ready = poll(&frame_event, 1, 250);
      if (frame_ready == 0) {
        continue;
      }
      if (frame_ready < 0 ||
          (frame_event.revents & (POLLERR | POLLHUP | POLLNVAL))) {
        break;
      }
      PreviewFrameMessage frame{};
      base::ScopedFD dma_buf;
      if (!ReceiveFrame(client, &frame, &dma_buf)) {
        break;
      }

      gfx::NativePixmapHandle pixmap;
      pixmap.modifier = frame.modifier;
      struct stat object{};
      if (fstat(dma_buf.get(), &object) != 0 || object.st_size <= 0) break;
      const uint64_t buffer_size = static_cast<uint64_t>(object.st_size);
      pixmap.planes.emplace_back(frame.pitch, frame.offset,
                                 buffer_size,
                                 std::move(dma_buf));
      gfx::GpuMemoryBufferHandle handle(std::move(pixmap));
      const gfx::Size size(frame.width, frame.height);
      const viz::SharedImageFormat format =
          frame.fourcc == kDrmFormatAbgr8888
              ? viz::SinglePlaneFormat::kRGBA_8888
              : viz::SinglePlaneFormat::kBGRA_8888;
      const int ack_fd = fcntl(client, F_DUPFD_CLOEXEC, 0);
      std::lock_guard<std::mutex> lock(pending_mutex_);
      if (pending_frame_) {
        SendPreviewAck(std::move(pending_frame_->ack_fd),
                       pending_frame_->monotonic_ns, 1);
      }
      pending_frame_ = PendingFrame{std::move(handle), size, format,
                                    base::ScopedFD(ack_fd), frame.monotonic_ns};
    }
    {
      std::lock_guard<std::mutex> lock(pending_mutex_);
      if (pending_frame_) {
        SendPreviewAck(std::move(pending_frame_->ack_fd),
                       pending_frame_->monotonic_ns, 1);
        pending_frame_.reset();
      }
      stream_reset_pending_ = true;
    }
    close(client);
  }
}

void TmaKmsPreview::PresentLatestFrame() {
  std::optional<PendingFrame> frame;
  bool reset = false;
  {
    std::lock_guard<std::mutex> lock(pending_mutex_);
    reset = stream_reset_pending_;
    stream_reset_pending_ = false;
    frame = std::move(pending_frame_);
    pending_frame_.reset();
  }
  const int64_t now = base::TimeTicks::Now().since_origin().InNanoseconds();
  const bool stale = now <= 0 || PreviewFrameMustClear(last_frame_ns_, static_cast<uint64_t>(now));
  if (reset || stale) {
    layer_->ClearTexture();
    layer_->SetVisible(false);
    last_frame_ns_ = 0;
  }
  if (!frame) return;
  if (bounds_enabled_ && now > 0 && PreviewFrameIsFresh(frame->monotonic_ns, static_cast<uint64_t>(now))) {
    SetFrame(std::move(frame->handle), frame->size, frame->format,
             std::move(frame->ack_fd), frame->monotonic_ns);
  } else {
    SendPreviewAck(std::move(frame->ack_fd), frame->monotonic_ns, 1);
  }
}

void TmaKmsPreview::SetFrame(gfx::GpuMemoryBufferHandle handle,
                             const gfx::Size &size,
                             viz::SharedImageFormat format,
                             base::ScopedFD ack_fd, uint64_t monotonic_ns) {
  if (!shared_images_ ||
      handle.type != gfx::GpuMemoryBufferType::NATIVE_PIXMAP ||
      size.IsEmpty()) {
    SendPreviewAck(std::move(ack_fd), monotonic_ns, 1);
    layer_->ClearTexture();
    layer_->SetVisible(false);
    last_frame_ns_ = 0;
    return;
  }
  const gpu::SharedImageInfo info(format, size, gfx::ColorSpace::CreateSRGB(),
                                  gpu::SHARED_IMAGE_USAGE_DISPLAY_READ,
                                  "tms-kms-preview");
  auto image = shared_images_->CreateSharedImage(info, std::move(handle));
  if (!image) {
    SendPreviewAck(std::move(ack_fd), monotonic_ns, 1);
    layer_->ClearTexture();
    layer_->SetVisible(false);
    last_frame_ns_ = 0;
    return;
  }

  auto resource = viz::TransferableResource::Make(
      image, viz::TransferableResource::ResourceSource::kVideo,
      image->creation_sync_token());
  base::ScopedFD presentation_ack;
  if (ack_fd.is_valid() && presentation_requests_->load() < 3) {
    presentation_ack.reset(fcntl(ack_fd.get(), F_DUPFD_CLOEXEC, 0));
    if (presentation_ack.is_valid()) presentation_requests_->fetch_add(1);
  }
  auto release = base::BindOnce(
      [](scoped_refptr<gpu::ClientSharedImage> released_image,
         base::ScopedFD frame_ack_fd, uint64_t frame_monotonic_ns,
         const gpu::SyncToken &sync_token, bool is_lost) {
        // TextureLayer/Viz can still hold another reference while invoking
        // the resource release callback. DestroySharedImage() CHECKs that its
        // argument is the sole reference; update the token and let the last
        // owner release the shared image instead.
        released_image->UpdateDestructionSyncToken(sync_token);
        released_image.reset();
        SendPreviewAck(std::move(frame_ack_fd), frame_monotonic_ns,
                       is_lost ? 1 : 0);
      },
      image, std::move(ack_fd), monotonic_ns);
  layer_->SetTransferableResource(resource, std::move(release), size);
  layer_->SetVisible(true);
  last_frame_ns_ = monotonic_ns;
  if (auto* compositor = layer_->GetCompositor()) {
    if (presentation_ack.is_valid()) {
      compositor->RequestPresentationTimeForNextFrame(base::BindOnce(
          [](base::ScopedFD peer, std::shared_ptr<std::atomic<unsigned>> requests,
             const gfx::PresentationFeedback& feedback) {
            requests->fetch_sub(1);
            const int64_t time_ns = feedback.timestamp.since_origin().InNanoseconds();
            if (!feedback.failed() && time_ns > 0)
              SendPreviewAck(std::move(peer), static_cast<uint64_t>(time_ns), 2);
          }, std::move(presentation_ack), presentation_requests_));
    }
  } else if (presentation_ack.is_valid()) {
    presentation_requests_->fetch_sub(1);
  }
}

} // namespace tma
