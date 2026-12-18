#!/bin/bash
# Ubuntu 26.04 desktop bootstrap. Run as your normal user in an interactive
# terminal. Every step compares against the current state, so reruns skip what
# is already configured and continue with what is missing.

set -Eeuo pipefail

script_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
source "$script_dir/../common/scripts/preflight.sh"
source "$script_dir/../common/scripts/lib.sh"
require_ubuntu

if [[ "$EUID" == 0 || ! -t 0 ]]; then
  echo 'Run as your normal user in an interactive terminal.' >&2
  exit 1
fi

# Keep the log outside the temporary checkout used by the piped installer.
log_file="${BOOTSTRAP_LOG_FILE:-/tmp/bootstrap.log}"
mkdir -p -- "$(dirname -- "$log_file")"
(umask 077; : >> "$log_file")
exec > >(tee -a "$log_file") 2>&1
# Every .bak written in this run, including by configure.zsh; printed on exit.
export BOOTSTRAP_BACKUP_LIST="$(mktemp)"

confirm() {
  local answer
  printf '%s [y/N] ' "$1"
  IFS= read -r answer && [[ "$answer" == [yY] ]]
}

package_status() {
  dpkg-query -W -f='${db:Status-Status}' -- "$1" 2>/dev/null || true
}

write_if_changed() {
  local destination="$1" content
  content="$(cat)"
  if ! printf '%s\n' "$content" | cmp -s -- - "$destination"; then
    sudo mkdir -p -- "$(dirname -- "$destination")"
    printf '%s\n' "$content" | sudo tee -- "$destination" >/dev/null
  fi
}

configure_hostname() {
  if ! grep -Eq '^[[:space:]]*127\.0\.1\.1[[:space:]]+ubuntu([[:space:]]|$)' /etc/hosts; then
    if [[ ! -e /etc/hosts.bak ]]; then
      sudo cp -p /etc/hosts /etc/hosts.bak
      printf '%s\n' /etc/hosts.bak >> "$BOOTSTRAP_BACKUP_LIST"
    fi
    if grep -Eq '^[[:space:]]*127\.0\.1\.1[[:space:]]+' /etc/hosts; then
      sudo sed -E -i 's/^([[:space:]]*127\.0\.1\.1[[:space:]]+)[^[:space:]#]+/\1ubuntu/' /etc/hosts
    else
      printf '127.0.1.1\tubuntu\n' | sudo tee -a /etc/hosts >/dev/null
    fi
  fi
  if [[ "$(hostnamectl --static)" != ubuntu ]]; then
    sudo hostnamectl set-hostname ubuntu
  fi
}

configure_ubuntu_sources() {
  local official_mirror aliyun_mirror source_file
  # Also matches country mirrors such as cn.archive.ubuntu.com.
  official_mirror='https?://([[:alnum:]-]+\.)?(archive|security)\.ubuntu\.com/ubuntu'
  aliyun_mirror='https://mirrors.aliyun.com/ubuntu'
  for source_file in /etc/apt/sources.list.d/ubuntu.sources /etc/apt/sources.list; do
    [[ -f "$source_file" ]] || continue
    if ! grep -Eq "$official_mirror|https?://ports\.ubuntu\.com/ubuntu-ports" "$source_file"; then
      continue
    fi
    if [[ ! -e "$source_file.bak" ]]; then
      sudo cp -p -- "$source_file" "$source_file.bak"
      printf '%s\n' "$source_file.bak" >> "$BOOTSTRAP_BACKUP_LIST"
    fi
    log_info "Switching $source_file to Aliyun."
    sudo sed -E -i \
      -e "s@$official_mirror@$aliyun_mirror@g" \
      -e "s@https?://ports\.ubuntu\.com/ubuntu-ports@https://mirrors.aliyun.com/ubuntu-ports@g" \
      -- "$source_file"
  done
}

remove_snap_apps() {
  local installed pending removed name
  if command -v snap >/dev/null; then
    while true; do
      # 'snap list' prints a message on stderr and succeeds when no snaps remain;
      # when the daemon is unreachable it fails, and 'apt purge snapd' below
      # takes care of the remaining state.
      installed="$(LC_ALL=C snap list 2>/dev/null || true)"
      # snapd lists itself and cannot remove its own snap while it runs.
      pending="$(awk 'NR > 1 && $1 != "snapd" { print $1 }' <<< "$installed")"
      [[ -n "$pending" ]] || break

      # Remove dependents before bases and content providers. Retry after each pass.
      removed=false
      while IFS= read -r name; do
        if sudo snap remove --purge "$name"; then
          removed=true
        fi
      done <<< "$pending"
      if [[ "$removed" == false ]]; then
        echo 'Some snaps could not be removed. Resolve the errors above and rerun bootstrap.' >&2
        return 1
      fi
    done
  fi
}

remove_snap() {
  local snapd_status firefox_version remove_packages=() paths=() mounts homes uid home path
  snapd_status="$(package_status snapd)"
  firefox_version="$(dpkg-query -W -f='${Version}' -- firefox 2>/dev/null || true)"
  if [[ "$firefox_version" == *snap* ]]; then
    remove_packages+=(firefox)
  fi
  if [[ -n "$snapd_status" && "$snapd_status" != not-installed ]]; then
    remove_packages+=(snapd)
  fi

  homes="$(getent -s files passwd)"
  for path in /snap /var/snap /var/lib/snapd /var/cache/snapd; do
    if [[ -e "$path" || -L "$path" ]]; then paths+=("$path"); fi
  done
  while IFS=: read -r _ _ uid _ _ home _; do
    # System accounts keep uid below 1000; 65534 is nobody. Root keeps its
    # snapshot data under /root, which the uid check alone would miss.
    if [[ "$home" == /root || ( "$uid" -ge 1000 && "$uid" -ne 65534 ) ]]; then
      if [[ -e "$home/snap" || -L "$home/snap" ]]; then paths+=("$home/snap"); fi
    fi
  done <<< "$homes"

  if command -v snap >/dev/null || (( ${#remove_packages[@]} || ${#paths[@]} )); then
    if ! confirm 'Remove Snap apps, snapshots and user data, then block snapd in APT?'; then
      echo 'Snap removal declined. Rerun bootstrap to continue.' >&2
      exit 1
    fi
    remove_snap_apps
    if (( ${#remove_packages[@]} )); then
      sudo apt-get purge -y "${remove_packages[@]}"
    fi
  fi

  # Inspect all mounts before deleting the remaining files, including nested user mounts.
  if (( ${#paths[@]} )); then
    mounts="$(findmnt --raw --noheadings --output TARGET)"
    for path in "${paths[@]}"; do
      if [[ $'\n'"$mounts"$'\n' == *$'\n'"$path"$'\n'* || $'\n'"$mounts" == *$'\n'"$path/"* ]]; then
        echo "Snap mounts remain under $path. Unmount them and rerun bootstrap." >&2
        return 1
      fi
    done
    sudo rm -rf --one-file-system -- "${paths[@]}"
  fi
  write_if_changed /etc/apt/preferences.d/configs-nosnap <<'EOF'
Package: snapd
Pin: version *
Pin-Priority: -10
EOF
}

prepare_apt() {
  # A numbered dpkg update file means an earlier package transaction was interrupted.
  if compgen -G '/var/lib/dpkg/updates/[0-9]*' >/dev/null; then
    sudo dpkg --configure --pending
  fi
}

configure_firefox_source() (
  local key_url keyring
  key_url=https://packages.mozilla.org/apt/repo-signing-key.gpg
  keyring=/etc/apt/keyrings/packages.mozilla.org.asc
  # Download the key only when it is missing or invalid, before writing the source.
  if ! grep -qx -- '-----BEGIN PGP PUBLIC KEY BLOCK-----' "$keyring" 2>/dev/null ||
     ! grep -qx -- '-----END PGP PUBLIC KEY BLOCK-----' "$keyring" 2>/dev/null; then
    local key_file
    key_file="$(mktemp)"
    trap 'rm -f -- "$key_file"' EXIT
    # apt-helper is part of APT and works before installing wget or curl.
    /usr/lib/apt/apt-helper download-file "$key_url" "$key_file"
    grep -qx -- '-----BEGIN PGP PUBLIC KEY BLOCK-----' "$key_file"
    grep -qx -- '-----END PGP PUBLIC KEY BLOCK-----' "$key_file"
    sudo install -D -m 0644 "$key_file" "$keyring"
  fi

  write_if_changed /etc/apt/sources.list.d/mozilla.sources <<'EOF'
Types: deb
URIs: https://packages.mozilla.org/apt
Suites: mozilla
Components: main
Signed-By: /etc/apt/keyrings/packages.mozilla.org.asc
EOF

  write_if_changed /etc/apt/preferences.d/mozilla <<'EOF'
Package: *
Pin: origin packages.mozilla.org
Pin-Priority: 1000

Package: firefox
Pin: release o=Ubuntu
Pin-Priority: -1
EOF
)

install_packages() {
  local package
  local -a missing=() packages=(
    # Base system and shell
    zsh ca-certificates git openssh-client openssh-server fontconfig
    # Build toolchain
    build-essential cmake gdb pkg-config
    # C/C++ language servers
    clang clangd lldb clang-format
    # CLI utilities and desktop apps
    btop jq ffmpeg firefox ghostty tmux
    python3 vim zip unzip tealdeer
  )
  case "${XDG_CURRENT_DESKTOP:-}" in
    *GNOME*) packages+=(ibus ibus-libpinyin) ;;
  esac
  for package in "${packages[@]}"; do
    if [[ "$(package_status "$package")" != installed ]]; then
      missing+=("$package")
    fi
  done
  if (( ${#missing[@]} == 0 )); then
    log_info 'APT packages already installed.'
    return 0
  fi
  sudo apt-get -o APT::Update::Error-Mode=any update
  sudo apt-get install -y --no-install-recommends "${missing[@]}"
}

configure_journald() {
  local config_file=/etc/systemd/journald.conf.d/retention.conf
  local config='[Journal]
MaxRetentionSec=30day
SystemMaxUse=500M'

  if printf '%s\n' "$config" | cmp -s -- - "$config_file"; then
    return 0
  fi
  write_if_changed "$config_file" <<< "$config"
  sudo systemctl restart systemd-journald.service
}

configure_printing() {
  local unit state
  for unit in cups.service cups.socket cups.path cups-browsed.service; do
    if ! state="$(systemctl show --property=LoadState --value "$unit")" &&
       [[ "$state" != not-found ]]; then
      return 1
    fi
    if [[ "$state" == not-found ]]; then
      continue
    elif [[ "$state" != masked ]]; then
      sudo systemctl mask --now "$unit"
    elif systemctl is-active --quiet "$unit"; then
      sudo systemctl stop "$unit"
    fi
  done
}

enable_at_boot() {
  local unit="$1"
  if [[ "$(systemctl is-enabled "$unit")" != enabled ]]; then
    sudo systemctl enable --now "$unit"
  elif ! systemctl is-active --quiet "$unit"; then
    sudo systemctl start "$unit"
  fi
}

configure_ssh() {
  # Ubuntu uses socket activation for fresh OpenSSH installations.
  if [[ "$(systemctl is-enabled ssh.service)" == enabled ]]; then
    enable_at_boot ssh.service
  else
    enable_at_boot ssh.socket
  fi
}

configure_firewall() {
  local firewall_status
  if ! command -v ufw >/dev/null || ! ip link show tailscale0 >/dev/null 2>&1; then
    echo 'UFW or tailscale0 is unavailable. Skipping remote firewall configuration.'
    return 0
  fi

  firewall_status="$(sudo env LC_ALL=C ufw status verbose)"
  if grep -qx 'Status: active' <<< "$firewall_status" &&
     grep -qE '^Default: deny \(incoming\), allow \(outgoing\)' <<< "$firewall_status" &&
     grep -qE '^22/tcp on tailscale0[[:space:]]+ALLOW IN[[:space:]]+Anywhere([[:space:]]|$)' <<< "$firewall_status" &&
     grep -qE '^3389/tcp on tailscale0[[:space:]]+ALLOW IN[[:space:]]+Anywhere([[:space:]]|$)' <<< "$firewall_status"; then
    echo 'UFW already allows SSH and RDP via Tailscale. Skipping firewall configuration.'
    return 0
  fi

  if ! confirm 'Apply UFW defaults and allow SSH/RDP via Tailscale?'; then
    return 0
  fi

  sudo ufw allow in on tailscale0 to any port 22 proto tcp comment 'SSH via Tailscale'
  sudo ufw allow in on tailscale0 to any port 3389 proto tcp comment 'RDP TCP via Tailscale'
  sudo ufw default deny incoming
  sudo ufw default allow outgoing
  sudo ufw --force enable
  sudo ufw status verbose
}

# 'step' is global so the traps below can name the failing step.
step='initialize logging'
bootstrap_completed=false
on_exit() {
  local code=$?
  trap - EXIT
  if [[ -s "$BOOTSTRAP_BACKUP_LIST" ]]; then
    log_info 'Backups created in this run:'
    awk '!seen[$0]++ { print "  " $0 }' "$BOOTSTRAP_BACKUP_LIST"
  else
    log_info 'No backups were created in this run.'
  fi
  rm -f -- "$BOOTSTRAP_BACKUP_LIST"
  if [[ "$bootstrap_completed" == true ]]; then
    log_info 'BOOTSTRAP SUCCESS'
  else
    log_info "BOOTSTRAP STOPPED (exit code: $code)"
  fi
}
trap on_exit EXIT
trap 'log_info "FAILED $step (exit $?). Log: $log_file" >&2' ERR
trap 'log_info "Interrupted by user."; exit 130' INT
trap 'log_info "Received termination signal."; exit 143' TERM
log_info "Ubuntu bootstrap. Log: $log_file"

## 1. Set the host name and prepare Ubuntu repositories.
run_step 'Configure hostname' configure_hostname
run_step 'Configure Ubuntu APT sources' configure_ubuntu_sources

## 2. Remove Snap before adding Mozilla Firefox to APT.
run_step 'Resume interrupted APT configuration if needed' prepare_apt
run_step 'Remove Snap' remove_snap
run_step 'Configure Firefox APT source' configure_firefox_source
run_step 'Install system packages' install_packages

## 3. Apply system services before entering the user environment.
run_step 'Configure journald retention' configure_journald
case "${XDG_CURRENT_DESKTOP:-}" in
  *GNOME*) run_step 'Disable printing services' configure_printing ;;
esac

## 4. Install user tools, deploy desktop and shell settings, and offer the
##    optional GitHub and Tailscale setup.
run_step 'Configure user environment' /bin/zsh "$script_dir/configure.zsh"

## 5. Start SSH before changing firewall rules; the firewall step is skipped
##    when Tailscale was not set up.
run_step 'Enable OpenSSH server' configure_ssh
run_step 'Configure remote firewall' configure_firewall
log_info 'Ubuntu bootstrap complete. Sign out and sign back in to use Zsh and the new input settings.'
bootstrap_completed=true
