#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
API_BASE_URL="$(node --input-type=module -e '
  import { productionOrigin } from "./backend/src/production-origin.js";
  try {
    console.log(productionOrigin(process.env.API_BASE_URL, "API_BASE_URL"));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
')"
flutter_version="$(cat .flutter-version)"
flutter_sdk_dir="${FLUTTER_SDK_DIR:-/tmp/albaik-flutter-${flutter_version}}"
if ! command -v flutter >/dev/null 2>&1; then
  if [ ! -x "$flutter_sdk_dir/bin/flutter" ]; then
    git clone --depth 1 --branch "$flutter_version" https://github.com/flutter/flutter.git "$flutter_sdk_dir"
  fi
  export PATH="$flutter_sdk_dir/bin:$PATH"
fi
# First use can download Dart and build the Flutter CLI, writing progress to stdout.
# Bootstrap it in a separate command so the version check gets only JSON.
flutter config --enable-web --no-analytics
flutter_version_json="$(flutter --version --machine)"
if [[ "$(node -p 'JSON.parse(require("node:fs").readFileSync(0, "utf8")).frameworkVersion' <<< "$flutter_version_json")" != "$flutter_version" ]]; then
  echo "This deployment requires Flutter $flutter_version." >&2
  exit 1
fi
flutter pub get --enforce-lockfile
dart run scripts/generate_brand_icons.dart
flutter build web --release --no-pub --no-web-resources-cdn --pwa-strategy none \
  --dart-define="API_BASE_URL=${API_BASE_URL}"
test -s build/web/main.dart.js
cp scripts/retire-flutter-worker.js build/web/flutter_service_worker.js

# Serve old portal bookmarks even on static sites created without the Blueprint.
# The app entry point normalizes these URLs to the refresh-safe fragment routes.
for portal in admin superadmin branch employee; do
  mkdir -p "build/web/$portal"
  cp build/web/index.html "build/web/$portal/index.html"
  cp build/web/index.html "build/web/$portal.html"
done
