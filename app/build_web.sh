#!/usr/bin/env bash
# Builds the web app so phones always get the newest version:
#  - each build gets a unique ID, written to build/web/build_id.txt and baked into the app, which reloads itself
#    when the server's ID changes (see lib/update_check_web.dart);
#  - file names carry a content hash, so a browser can never mix an old main.dart.js with a new page.
set -euo pipefail
cd "$(dirname "$0")"
id="$(date -u +%Y%m%d%H%M%S)-$(git rev-parse --short HEAD 2>/dev/null || echo local)"
flutter build web --release --web-content-hash --dart-define=BUILD_ID="$id" "$@"
printf '%s\n' "$id" > build/web/build_id.txt
echo "Built web app $id"
