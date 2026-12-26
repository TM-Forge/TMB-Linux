// Owner: Time And Time Studio
// Date: 2026-10-09 08:50 +0700

#include <cstdio>
#include <span>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "content/public/app/content_main.h"
#include "tma/app/tma_main_delegate.h"
#include "tma/app/tma_single_instance.h"

namespace {

using Args = std::span<const char* const>;

// Chromium launches every helper -- renderer, GPU, zygote, utility -- off this
// same binary and names it on the command line with --type=<kind>. That is the
// one thing a process may legitimately carry, so a command line without it is
// the browser process, and therefore the only one a human can have started.
bool LaunchedByChromium(Args args) {
  for (const char* const arg : args) {
    if (std::string_view(arg).starts_with("--type=")) {
      return true;
    }
  }
  return false;
}

// --version is the shell's own
// identity: the id a compositor matches the window by, and the release number
// from APP_VERSION, and nothing else. --version-browser is the Chromium
// underneath, bare, for anything that means to compare rather than read.
// TMS additionally reports its native media wire versions before any browser
// startup so pack/update can reject an incompatible shell without a window.
//
// Matched against raw argv rather than base::CommandLine so that this sees
// exactly what was typed: Chromium appends switches to its own command line as
// it starts up, and none of those are a request anyone made of TMA.
bool PrintVersion(Args args) {
  if (args.size() != 1) {
    return false;
  }
  const std::string_view arg(args.front());
  if (arg == "--version") {
    std::printf("%s %s\n", TMA_APP_ID, TMA_VERSION);
    return true;
  }
  if (arg == "--version-browser") {
    std::printf("Chromium %s\n", TMA_CHROMIUM_VERSION);
    return true;
  }
#if defined(TMA_ENABLE_KMS_PREVIEW)
  if (arg == "--version-tms-media") {
    std::printf("TMS_GPU_BRIDGE=3 preview=3 overlay=2\n");
    return true;
  }
#endif
  return false;
}

void RefuseArguments(Args args) {
  std::string joined;
  bool first = true;
  for (const char* const arg : args) {
    if (!first) {
      joined += ' ';
    }
    first = false;
    joined += arg;
  }
  std::fprintf(stderr,
               "error: TMA refused '%s'.\n"
               "       The only flags TMA accepts are --version,\n"
               "       --version-browser and --activate. TMA exits here rather\n"
               "       than starting: no window opens and this argument is\n"
               "       never read.\n",
               joined.c_str());
}

// --activate asks the already-running shell to raise its window. When no
// listener answers, the request is dropped and a normal shell starts instead,
// so an old build without the socket keeps working.
bool ActivateExistingInstance() {
  return tma::SingleInstanceServer::Activate(TMA_APP_ID);
}

}  // namespace

int main(int argc, const char** argv) {
  // argv[0] is the program itself; everything after it is a request the shell
  // is not making. argc is always at least 1, so subspan(1) is in range.
  const Args all{argv, static_cast<size_t>(argc)};
  const Args tail = all.subspan(1);
  bool start_without_activate = false;

  if (!tail.empty() && !LaunchedByChromium(tail)) {
    if (PrintVersion(tail)) {
      return 0;
    }
    if (tail.size() == 1 && std::string_view(tail.front()) == "--activate") {
      if (ActivateExistingInstance()) {
        return 0;
      }
      // No running instance answered. Start one normally; the request itself
      // is not passed to Chromium.
      start_without_activate = true;
    } else {
      RefuseArguments(tail);
      return 2;
    }
  }

  tma::TmaMainDelegate delegate;
  content::ContentMainParams params(&delegate);
  std::vector<const char*> filtered_argv;
  if (start_without_activate) {
    filtered_argv.push_back(argv[0]);
    params.argc = 1;
    params.argv = filtered_argv.data();
  } else {
    params.argc = argc;
    params.argv = argv;
  }
  return content::ContentMain(std::move(params));
}
