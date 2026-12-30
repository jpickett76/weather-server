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
PROFILES=""
if [ -f app/build/web/index.html ]; then
  PROFILES="--profile site"
  echo "   Found the built web app, so it will be served too."
fi
sg docker -c "cd '$DIR' && docker compose ${PROFILES:+$PROFILES }up -d --build"

if [ -n "$HOST" ]; then
  echo "== Caddy: https://$HOST"
  command -v caddy >/dev/null || { sudo apt-get update && sudo apt-get install -y caddy; }
  CADDYFILE=/etc/caddy/Caddyfile
  MARK="# weather-server site v2"
  BLOCK=$(mktemp)
  # /v1/* and /up go to the weather server; everything else is the web app (if it's running).
  cat > "$BLOCK" <<EOF
$HOST {
	$MARK: API to the weather server, everything else to the web app
	encode gzip
	@api path /v1/* /up
	handle @api {
		reverse_proxy 127.0.0.1:3000
	}
	handle {
		reverse_proxy 127.0.0.1:3001
	}
	header {
		Strict-Transport-Security "max-age=31536000"
		X-Content-Type-Options nosniff
		Referrer-Policy no-referrer
		-Server
	}
}
EOF
  changed=""
  if ! sudo grep -q "^$HOST {" "$CADDYFILE" 2>/dev/null; then
    [ -f "$CADDYFILE" ] && sudo cp "$CADDYFILE" "$CADDYFILE.bak-$(date +%Y%m%d-%H%M%S)"
    # A fresh Caddy install comes with a demo site on port 80 that would block HTTPS certificates.
    if sudo grep -q '^:80 {' "$CADDYFILE" 2>/dev/null && ! sudo grep -q '^[a-z0-9].* {' "$CADDYFILE"; then
      echo "   Replacing Caddy's demo page."
      sudo truncate -s 0 "$CADDYFILE"
    fi
    { printf '\n# Weather server (%s), over HTTPS. The certificate is automatic.\n' "$DIR"; cat "$BLOCK"; } | sudo tee -a "$CADDYFILE" >/dev/null
    changed=added
  elif ! sudo awk -v h="$HOST {" '$0==h{in_block=1} in_block&&/weather-server site v2/{found=1} in_block&&$0=="}"{in_block=0} END{exit !found}' "$CADDYFILE"; then
    # The site is there from an older version of this script: swap in the new block, leave everything else alone.
    echo "   Updating the existing $HOST site so it also serves the web app."
    sudo cp "$CADDYFILE" "$CADDYFILE.bak-$(date +%Y%m%d-%H%M%S)"
    NEW=$(mktemp)
    sudo awk -v h="$HOST {" -v blockfile="$BLOCK" '
      $0==h { while ((getline line < blockfile) > 0) print line; skip=1; next }
      skip && $0=="}" { skip=0; next }
      !skip { print }' "$CADDYFILE" > "$NEW"
    sudo cp "$NEW" "$CADDYFILE"
    rm -f "$NEW"
    changed=updated
  fi
  rm -f "$BLOCK"
  if [ -n "$changed" ]; then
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
  if [ -n "$PROFILES" ]; then
    echo "The web app is at https://$HOST. On an iPhone, open it in Safari and use Share, then Add to Home Screen."
  else
    echo "To serve the web app too: cd app && flutter build web --release, then run this script again."
  fi
else
  echo "To let phones reach it, follow \"Let phones reach it\" in README.md."
fi
