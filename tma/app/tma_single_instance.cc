// Owner: Time And Time Studio
// Date: 2026-11-18

#include "tma/app/tma_single_instance.h"

#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <fcntl.h>
#include <unistd.h>

#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <utility>

#include "base/functional/bind.h"
#include "base/location.h"
#include "base/logging.h"

namespace tma {

namespace {

constexpr char kRaiseRequest[] = "raise\n";
int lock_fd = -1;

bool FillAddress(const std::string& path, sockaddr_un* address) {
  if (path.empty() || path.size() >= sizeof(address->sun_path)) {
    return false;
  }
  // Build the address in a zero-initialised local and copy it whole: path.copy
  // writes exactly path.size() bytes, and the aggregate clear leaves the rest
  // of sun_path as the terminating NUL. This avoids the raw memset/memcpy calls
  // that Chromium's unsafe-buffer-usage check now rejects.
  sockaddr_un filled = {};
  filled.sun_family = AF_UNIX;
  path.copy(filled.sun_path, path.size());
  *address = filled;
  return true;
}

}  // namespace

int AcquireSingleInstance() {
  if (lock_fd >= 0) {
    return 1;
  }
  const char* runtime = std::getenv("XDG_RUNTIME_DIR");
  if (!runtime || !*runtime) {
    return -1;
  }
  const std::string path =
      std::string(runtime) + "/" + TMA_APP_ID + ".instance.lock";
  lock_fd = open(path.c_str(), O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0600);
  if (lock_fd < 0) {
    return -1;
  }
  if (flock(lock_fd, LOCK_EX | LOCK_NB) == 0) {
    return 1;
  }
  const int error = errno;
  close(lock_fd);
  lock_fd = -1;
  if (error == EWOULDBLOCK || error == EAGAIN) {
    return 0;
  }
  return -1;
}

SingleInstanceServer::SingleInstanceServer() = default;

SingleInstanceServer::~SingleInstanceServer() {
  stop_.store(true);
  if (listen_fd_ >= 0) {
    // shutdown() wakes a blocking accept() without closing the descriptor
    // from under the accept thread.
    shutdown(listen_fd_, SHUT_RDWR);
    close(listen_fd_);
    listen_fd_ = -1;
  }
  if (thread_.joinable()) {
    thread_.join();
  }
}

std::string SingleInstanceServer::SocketPath(std::string_view app_id) {
  const char* runtime_dir = std::getenv("XDG_RUNTIME_DIR");
  if (!runtime_dir || *runtime_dir == '\0' || app_id.empty()) {
    return {};
  }
  std::string path(runtime_dir);
  if (path.back() != '/') {
    path.push_back('/');
  }
  path.append(app_id);
  path.append(".activate.sock");
  return path;
}

bool SingleInstanceServer::Start(std::string_view app_id,
                                 RaiseCallback on_raise) {
  if (listen_fd_ >= 0) {
    return true;
  }
  const std::string path = SocketPath(app_id);
  sockaddr_un address;
  if (!FillAddress(path, &address)) {
    return false;
  }

  int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
  if (fd < 0) {
    return false;
  }
  // A socket left behind by a crash is not a live listener; the launch lock
  // already guarantees no second shell is binding this path.
  unlink(path.c_str());
  if (bind(fd, reinterpret_cast<const sockaddr*>(&address), sizeof(address)) !=
          0 ||
      listen(fd, 8) != 0 || chmod(path.c_str(), 0600) != 0) {
    PLOG(WARNING) << "cannot create activation socket " << path;
    close(fd);
    unlink(path.c_str());
    return false;
  }

  listen_fd_ = fd;
  task_runner_ = base::SequencedTaskRunner::GetCurrentDefault();
  on_raise_ = std::move(on_raise);
  thread_ = std::thread(&SingleInstanceServer::Run, this);
  return true;
}

void SingleInstanceServer::Run() {
  while (!stop_.load()) {
    int connection = accept4(listen_fd_, nullptr, nullptr, SOCK_CLOEXEC);
    if (connection < 0) {
      if (errno == EINTR) {
        continue;
      }
      break;
    }
    char buffer[32] = {};
    const ssize_t length = read(connection, buffer, sizeof(buffer) - 1);
    close(connection);
    if (length <= 0 || stop_.load()) {
      continue;
    }
    const std::string_view request(buffer, static_cast<size_t>(length));
    if (request.find("raise") == std::string_view::npos) {
      continue;
    }
    task_runner_->PostTask(FROM_HERE, on_raise_);
  }
}

bool SingleInstanceServer::Activate(std::string_view app_id) {
  const std::string path = SocketPath(app_id);
  sockaddr_un address;
  if (!FillAddress(path, &address)) {
    return false;
  }
  int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
  if (fd < 0) {
    return false;
  }
  bool sent = false;
  if (connect(fd, reinterpret_cast<const sockaddr*>(&address), sizeof(address)) ==
      0) {
    sent = send(fd, kRaiseRequest, sizeof(kRaiseRequest) - 1, MSG_NOSIGNAL) ==
           static_cast<ssize_t>(sizeof(kRaiseRequest) - 1);
  }
  close(fd);
  return sent;
}

}  // namespace tma
