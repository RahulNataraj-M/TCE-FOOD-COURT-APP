#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

STATIC_ONLY=false
WITH_BUILD=false
for arg in "$@"; do
  case "$arg" in
    --static-only) STATIC_ONLY=true ;;
    --with-build) WITH_BUILD=true ;;
    *)
      echo "Unknown option: $arg" >&2
      echo "Usage: $0 [--static-only] [--with-build]" >&2
      exit 2
      ;;
  esac
done

echo "==> [1/4] Running static, config & Cloud Functions checks (Node test runner)..."
node --test scripts/static-checks.mjs scripts/functions-test.mjs

if [[ "$STATIC_ONLY" == "true" ]]; then
  echo "==> Static-only mode requested; skipping Flutter stages."
  exit 0
fi

if ! command -v flutter >/dev/null 2>&1; then
  echo "ERROR: 'flutter' CLI was not found on PATH." >&2
  echo "Install Flutter SDK or pass --static-only to run non-Flutter checks." >&2
  exit 127
fi

CREATED_FIREBASE_STUB=false
cleanup() {
  if [[ "$CREATED_FIREBASE_STUB" == "true" && -f "lib/firebase_options.dart" ]]; then
    rm -f "lib/firebase_options.dart"
  fi
}
trap cleanup EXIT

if [[ ! -f "lib/firebase_options.dart" ]]; then
  echo "==> Generating temporary lib/firebase_options.dart stub for CI/analysis..."
  CREATED_FIREBASE_STUB=true
  cat > lib/firebase_options.dart <<'EOF'
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform => const FirebaseOptions(
    apiKey: 'ci-stub-api-key',
    appId: '1:000000000000:web:0000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'tce-foodcourt-app-ci',
  );
}
EOF
fi

echo "==> [2/4] Fetching Flutter dependencies..."
flutter pub get

echo "==> [3/4] Running Flutter static analyzer..."
flutter analyze --no-fatal-infos

echo "==> [4/4] Running Flutter test suite with coverage..."
flutter test --coverage --reporter expanded

if [[ "$WITH_BUILD" == "true" ]]; then
  echo "==> [Bonus] Running Flutter web release build check..."
  flutter build web --release
fi

echo "==> Testing pipeline completed successfully."
