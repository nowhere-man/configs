#!/usr/bin/env bash
set -euo pipefail

if [[ ${EUID} -eq 0 ]]; then
  echo "Run this script as your normal desktop user, without sudo." >&2
  exit 1
fi

for command_name in curl jq gzip sudo gsettings; do
  command -v "$command_name" >/dev/null || {
    echo "Missing command: $command_name" >&2
    exit 1
  }
done

read -rsp 'Paste the Mihomo subscription URL: ' subscription_url
echo
if [[ $subscription_url != https://* ]]; then
  echo "The subscription URL must use HTTPS." >&2
  exit 1
fi

case $(uname -m) in
  x86_64)
    asset_regex='^mihomo-linux-amd64-v[0-9]+\.[0-9]+\.[0-9]+\.gz$'
    ;;
  aarch64|arm64)
    asset_regex='^mihomo-linux-arm64-v[0-9]+\.[0-9]+\.[0-9]+\.gz$'
    ;;
  *)
    echo "Unsupported architecture: $(uname -m)" >&2
    exit 1
    ;;
esac

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
umask 077
api_secret=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')

release_json=$(curl -fsSL --retry 3 \
  https://api.github.com/repos/MetaCubeX/mihomo/releases/latest)
asset_url=$(jq -r --arg regex "$asset_regex" \
  '[.assets[] | select(.name | test($regex))][0].browser_download_url // empty' \
  <<<"$release_json")
version=$(jq -r '.tag_name' <<<"$release_json")

if [[ -z $asset_url ]]; then
  echo "Could not find the official Mihomo Linux release asset." >&2
  exit 1
fi

echo "Downloading Mihomo $version from the official MetaCubeX release..."
curl -fsSL --retry 3 "$asset_url" -o "$work_dir/mihomo.gz"
gzip -dc "$work_dir/mihomo.gz" >"$work_dir/mihomo"
chmod 0755 "$work_dir/mihomo"

cat >"$work_dir/config.yaml" <<EOF
mixed-port: 7890
allow-lan: false
bind-address: 127.0.0.1
mode: rule
log-level: info
ipv6: true
external-controller: 127.0.0.1:9090
secret: "$api_secret"

tun:
  enable: false

proxy-providers:
  subscription:
    type: http
    url: "$subscription_url"
    path: ./providers/subscription.yaml
    interval: 3600
    proxy: DIRECT
    health-check:
      enable: true
      url: https://www.gstatic.com/generate_204
      interval: 300
      timeout: 5000
      lazy: false

proxy-groups:
  - name: AUTO-NODES
    type: url-test
    use:
      - subscription
    url: https://www.gstatic.com/generate_204
    interval: 300
    timeout: 5000
    tolerance: 100
    lazy: false

  - name: AUTO
    type: fallback
    proxies:
      - AUTO-NODES
      - DIRECT
    url: https://www.gstatic.com/generate_204
    interval: 300
    timeout: 5000
    lazy: false

  - name: PROXY
    type: select
    proxies:
      - AUTO
      - DIRECT
    use:
      - subscription

rules:
  - IP-CIDR,100.64.0.0/10,DIRECT,no-resolve
  - IP-CIDR6,fd7a:115c:a1e0::/48,DIRECT,no-resolve
  - IP-CIDR,127.0.0.0/8,DIRECT,no-resolve
  - IP-CIDR,10.0.0.0/8,DIRECT,no-resolve
  - IP-CIDR,172.16.0.0/12,DIRECT,no-resolve
  - IP-CIDR,192.168.0.0/16,DIRECT,no-resolve
  - IP-CIDR6,fc00::/7,DIRECT,no-resolve
  - MATCH,PROXY
EOF

cat >"$work_dir/mihomoctl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

secret_file="$HOME/.config/mihomo/api-secret"
if [[ ! -r $secret_file ]]; then
  echo "Cannot read $secret_file" >&2
  exit 1
fi

api='http://127.0.0.1:9090'
auth="Authorization: Bearer $(<"$secret_file")"

case ${1:-} in
  nodes)
    curl -fsS -H "$auth" "$api/proxies/PROXY" |
      jq -r '.all[]'
    ;;
  current)
    curl -fsS -H "$auth" "$api/proxies/PROXY" |
      jq -r '.now'
    ;;
  select)
    [[ $# -eq 2 ]] || {
      echo 'Usage: mihomoctl select "NODE NAME"' >&2
      exit 1
    }
    jq -nc --arg name "$2" '{name: $name}' |
      curl -fsS -X PUT -H "$auth" -H 'Content-Type: application/json' \
        --data-binary @- "$api/proxies/PROXY"
    echo "Selected: $2"
    ;;
  auto)
    jq -nc '{name: "AUTO"}' |
      curl -fsS -X PUT -H "$auth" -H 'Content-Type: application/json' \
        --data-binary @- "$api/proxies/PROXY"
    echo 'Selected: AUTO'
    ;;
  direct)
    jq -nc '{name: "DIRECT"}' |
      curl -fsS -X PUT -H "$auth" -H 'Content-Type: application/json' \
        --data-binary @- "$api/proxies/PROXY"
    echo 'Selected: DIRECT'
    ;;
  update)
    curl -fsS -X PUT -H "$auth" \
      "$api/providers/proxies/subscription"
    echo 'Subscription updated.'
    ;;
  *)
    echo 'Usage: mihomoctl {nodes|current|select "NODE NAME"|auto|direct|update}' >&2
    exit 1
    ;;
esac
EOF
chmod 0755 "$work_dir/mihomoctl"

cat >"$work_dir/mihomo.service" <<'EOF'
[Unit]
Description=Mihomo proxy service
Wants=network-online.target tailscaled.service
After=network-online.target tailscaled.service

[Service]
Type=simple
User=mihomo
Group=mihomo
StateDirectory=mihomo
StateDirectoryMode=0750
ExecStart=/usr/local/bin/mihomo -d /var/lib/mihomo -f /etc/mihomo/config.yaml
Restart=on-failure
RestartSec=5s
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=strict
ReadWritePaths=/var/lib/mihomo

[Install]
WantedBy=multi-user.target
EOF

echo "Installing Mihomo and replacing the FlClash helper..."
sudo systemctl disable --now flclash-helper.service 2>/dev/null || true
if dpkg-query -W flclash >/dev/null 2>&1; then
  sudo apt-get purge -y flclash
fi
sudo rm -f /etc/systemd/system/flclash-helper.service
sudo systemctl daemon-reload

if ! getent group mihomo >/dev/null; then
  sudo groupadd --system mihomo
fi
if ! id mihomo >/dev/null 2>&1; then
  sudo useradd --system --gid mihomo --home-dir /var/lib/mihomo \
    --shell /usr/sbin/nologin mihomo
fi

sudo install -m 0755 "$work_dir/mihomo" /usr/local/bin/mihomo
sudo install -m 0755 "$work_dir/mihomoctl" /usr/local/bin/mihomoctl
sudo install -d -m 0750 -o root -g mihomo /etc/mihomo
sudo install -m 0640 -o root -g mihomo "$work_dir/config.yaml" /etc/mihomo/config.yaml
sudo install -m 0644 "$work_dir/mihomo.service" /etc/systemd/system/mihomo.service
sudo install -d -m 0750 -o mihomo -g mihomo /var/lib/mihomo/providers

sudo -u mihomo /usr/local/bin/mihomo \
  -t -d /var/lib/mihomo -f /etc/mihomo/config.yaml
sudo systemctl daemon-reload
sudo systemctl enable --now mihomo.service

install -d -m 0700 "$HOME/.config/mihomo"
printf '%s\n' "$api_secret" >"$HOME/.config/mihomo/api-secret"
chmod 0600 "$HOME/.config/mihomo/api-secret"

gsettings set org.gnome.system.proxy mode 'manual'
gsettings set org.gnome.system.proxy.http host '127.0.0.1'
gsettings set org.gnome.system.proxy.http port 7890
gsettings set org.gnome.system.proxy.https host '127.0.0.1'
gsettings set org.gnome.system.proxy.https port 7890
gsettings set org.gnome.system.proxy.socks host '127.0.0.1'
gsettings set org.gnome.system.proxy.socks port 7890
gsettings set org.gnome.system.proxy ignore-hosts \
  "['localhost', '127.0.0.0/8', '::1', '10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '100.64.0.0/10', 'fd7a:115c:a1e0::/48', '*.local', '*.ts.net']"

echo
echo "Installed Mihomo $version."
echo "Subscription refresh: every 1 hour, through DIRECT."
echo "TUN: disabled. GNOME system proxy: 127.0.0.1:7890."
echo "Management command: mihomoctl"
echo "Service status:"
sudo systemctl --no-pager --full status mihomo.service
