#!/usr/bin/env bash
# Open a URL in TMB, or hand it to the already-running TMB instance.
# Usage: tmb-open-url URL
set -euo pipefail
if (($# != 1)) || [[ -z "$1" ]]; then
  echo "usage: tmb-open-url URL" >&2
  exit 2
fi
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec "$HERE/tmb" --open-url "$1"
