#!/usr/bin/env bash
# Installs and starts the weather server on Linux Mint, Ubuntu or Debian.
#
#   ./install.sh                          # Docker and the server only (reach it through a Cloudflare Tunnel)
#   ./install.sh weather.example.com      # also serve it over HTTPS with Caddy at that address
#
# For the Caddy option, first point the address at this machine (an A record to your public IP, or a
# CNAME to a dynamic DNS name), and forward ports 80 and 443 on your router to this machine.
# It asks for your password (to install software) and, the first time, a contact email for the National
# Weather Service. Safe to run again: finished steps are skipped.
set -euo pipefail
cd "$(dirname "$0")"
DIR=$PWD
HOST="${1:-}"
if [ -n "$HOST" ] && ! [[ $HOST =~ ^[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]]; then
  echo "\"$HOST\" doesn't look like an address such as weather.example.com"; exit 1
fi

echo "== Docker"
if ! command -v docker >/dev/null || ! docker compose version >/dev/null 2>&1; then
  sudo apt-get update
  sudo apt-get install -y docker.io docker-compose-v2
fi
sudo systemctl enable --now docker
if ! id -nG "$USER" | grep -qw docker; then
  sudo usermod -aG docker "$USER"
  echo "   Added you to the docker group. Restart the computer later so every terminal can use Docker."
fi

echo "== Settings (.env)"
./setup.sh

echo "== Build and start (the first build can take 10-20 minutes on older machines)"
sg docker -c "cd '$DIR' && docker compose up -d --build"

if [ -n "$HOST" ]; then
  echo "== Caddy: https://$HOST"
  command -v caddy >/dev/null || { sudo apt-get update && sudo apt-get install -y caddy; }
  CADDYFILE=/etc/caddy/Caddyfile
  if ! sudo grep -q "^$HOST {" "$CADDYFILE" 2>/dev/null; then
    [ -f "$CADDYFILE" ] && sudo cp "$CADDYFILE" "$CADDYFILE.bak-$(date +%Y%m%d-%H%M%S)"
    # A fresh Caddy install comes with a demo site on port 80 that would block HTTPS certificates.
    if sudo grep -q '^:80 {' "$CADDYFILE" 2>/dev/null && ! sudo grep -q '^[a-z0-9].* {' "$CADDYFILE"; then
      echo "   Replacing Caddy's demo page."
      sudo truncate -s 0 "$CADDYFILE"
    fi
    sudo tee -a "$CADDYFILE" >/dev/null <<EOF

# Weather server ($DIR), over HTTPS. The certificate is automatic.
$HOST {
	encode gzip
	reverse_proxy 127.0.0.1:3000
	header {
		Strict-Transport-Security "max-age=31536000"
		X-Content-Type-Options nosniff
		Referrer-Policy no-referrer
		-Server
	}
}
EOF
    if sudo caddy validate --config "$CADDYFILE" --adapter caddyfile >/dev/null 2>&1; then
      sudo systemctl enable caddy >/dev/null 2>&1 || true
      sudo systemctl reload-or-restart caddy
    else
      echo "Caddy didn't accept the change, so the previous file was put back."
      backup=$(ls -t "$CADDYFILE".bak-* 2>/dev/null | head -1)
      if [ -n "$backup" ]; then sudo cp "$backup" "$CADDYFILE"; else sudo truncate -s 0 "$CADDYFILE"; fi
      exit 1
    fi
  fi
fi

echo "== Checking the data sources"
for _ in $(seq 1 60); do curl -fsS http://127.0.0.1:3000/up >/dev/null 2>&1 && break; sleep 5; done
sg docker -c "cd '$DIR' && docker compose exec -T web bin/rails check" || true

echo
echo "Done. The server starts by itself after a reboot."
if [ -n "$HOST" ]; then
  echo "Phones reach it at https://$HOST. Test it on a phone with Wi-Fi off: https://$HOST/v1/status"
else
  echo "To let phones reach it, follow \"Let phones reach it\" in README.md."
fi
