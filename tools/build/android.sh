#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../apps/client"
arch=${1:-arm64}
mode=${2:-release}
case "$arch" in
  armv7) target=android-arm; abi=armeabi-v7a;;
  arm64) target=android-arm64; abi=arm64-v8a;;
  x64) target=android-x64; abi=x86_64;;
  *) echo 'Uso: android.sh [armv7|arm64|x64] [debug|release]' >&2; exit 1;;
esac
case "$mode" in
  release) test -f android/key.properties || { echo 'Configure android/key.properties' >&2; exit 1; };;
  debug) ;;
  *) exit 1;;
esac
flutter pub get
flutter build apk "--$mode" --split-per-abi --target-platform "$target"
apk="build/app/outputs/flutter-apk/app-$abi-$mode.apk"
if ! unzip -Z1 "$apk" | awk -F/ -v abi="$abi" '
    $1 == "lib" && $3 != "" && $2 != abi { unexpected = 1 }
    $0 == "lib/" abi "/libflutter.so" { engine = 1 }
    END { exit (unexpected || !engine) }
'; then
  echo "O APK precisa conter o Flutter e bibliotecas da ABI $abi." >&2
  exit 1
fi
mkdir -p ../../dist
suffix=''; [[ "$mode" != debug ]] || suffix=-debug
cp "$apk" "../../dist/DoPapelAoDigital-android-$arch$suffix.apk"
