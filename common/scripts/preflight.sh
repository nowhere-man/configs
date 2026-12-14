# Platform gate shared by install.sh and ubuntu/bootstrap.sh, so the supported
# Ubuntu version is defined in exactly one place.

# require_ubuntu: exit unless this is Ubuntu 26.04.
# Ubuntu keeps VERSION_ID at 26.04 across point releases; VERSION tracks the
# point release and must not be compared.
require_ubuntu() {
  if [[ "$(uname -s)" != Linux || ! -r /etc/os-release ]]; then
    echo 'This script requires Ubuntu 26.04.' >&2
    exit 1
  fi
  source /etc/os-release
  if [[ "${ID:-}" != ubuntu || "${VERSION_ID:-}" != 26.04 ]]; then
    echo 'This script requires Ubuntu 26.04.' >&2
    exit 1
  fi
}
