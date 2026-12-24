// Owner: Time And Time Studio
// Date: 2026-11-18

#ifndef TMA_APP_TMA_SINGLE_INSTANCE_H_
#define TMA_APP_TMA_SINGLE_INSTANCE_H_

#include <atomic>
#include <string>
#include <string_view>
#include <thread>

#include "base/functional/callback.h"
#include "base/memory/scoped_refptr.h"
#include "base/task/sequenced_task_runner.h"

namespace tma {

// Process-lifetime lock. Returns 1 when this process owns the lock, 0 when
// another instance owns it, and -1 when the lock cannot be checked. Kept
// separate from the activation socket so the lock still works if the socket
// cannot be bound.
int AcquireSingleInstance();

// TMA is a Chromium Views shell with no GApplication/D-Bus name, so a second
// launch had no way to raise the existing window: the launch lock made it a
// silent no-op. This listener gives the running shell one small activation
// channel: a SOCK_STREAM Unix socket at
// $XDG_RUNTIME_DIR/<TMA_APP_ID>.activate.sock (mode 0600) that accepts the
// line "raise\n" and runs a callback on the UI thread.
//
// It is best-effort by design: if the socket cannot be created the shell still
// runs, and the shortcut only behaves like an ordinary second launch.
class SingleInstanceServer {
 public:
  using RaiseCallback = base::RepeatingClosure;

  SingleInstanceServer();
  SingleInstanceServer(const SingleInstanceServer&) = delete;
  SingleInstanceServer& operator=(const SingleInstanceServer&) = delete;
  ~SingleInstanceServer();

  // Owns the socket and starts the accept thread. False when
  // XDG_RUNTIME_DIR is unset or the socket cannot be bound.
  bool Start(std::string_view app_id, RaiseCallback on_raise);

  // Connects to a running instance and sends one "raise\n" request. False
  // when no listener is reachable.
  static bool Activate(std::string_view app_id);

 private:
  static std::string SocketPath(std::string_view app_id);
  void Run();

  int listen_fd_ = -1;
  std::atomic<bool> stop_{false};
  std::thread thread_;
  scoped_refptr<base::SequencedTaskRunner> task_runner_;
  RaiseCallback on_raise_;
};

}  // namespace tma

#endif  // TMA_APP_TMA_SINGLE_INSTANCE_H_
