#!/usr/bin/env bash
# Builds the Android app for installing on any phone, and puts it on the website at /download/home-front.apk.
#  - Signed with the release key (see "Android app" in the README); every update must use the same key.
#  - The build number counts minutes, so each build is newer than the last and installs over it as an update.
set -euo pipefail
cd "$(dirname "$0")"
flutter build apk --release --build-number="$(( $(date +%s) / 60 ))" "$@"
mkdir -p ../downloads
cp build/app/outputs/flutter-apk/app-release.apk ../downloads/home-front.apk.new
mv ../downloads/home-front.apk.new ../downloads/home-front.apk
echo "Built downloads/home-front.apk ($(du -h ../downloads/home-front.apk | cut -f1))"
