#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
tool_version=35.0.1
build_tools="${BUILD_TOOLS_DIR:-$sdk/build-tools/$tool_version}"
android_jar="${ANDROID_JAR:-$sdk/platforms/android-35/android.jar}"
main="$root/app/src/main"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
output="${1:-$root/build/pulse-elektronika-2.4.0-debug.apk}"
mkdir -p "$work/classes" "$work/dex" "$(dirname "$output")"

"$build_tools/aapt2" compile --dir "$main/res" -o "$work/res.zip"
"$build_tools/aapt2" link -I "$android_jar" --manifest "$main/AndroidManifest.xml" \
  --min-sdk-version 26 --target-sdk-version 35 --version-code 20400 --version-name 2.4.0 \
  --debug-mode -A "$main/assets" -R "$work/res.zip" --auto-add-overlay -o "$work/unsigned.apk"

source="$main/java/io/github/darudeboy/pulseelectronika/GameActivity.java"
if [[ -n "${ECJ_JAR:-}" ]]; then
  java -jar "$ECJ_JAR" -1.8 -proc:none -encoding UTF-8 -bootclasspath "$android_jar" -d "$work/classes" "$source"
else
  javac -source 8 -target 8 -proc:none -encoding UTF-8 -bootclasspath "$android_jar" -d "$work/classes" "$source"
fi
mapfile -d '' -t classes < <(find "$work/classes" -name '*.class' -print0)
"$build_tools/d8" --min-api 26 --lib "$android_jar" --output "$work/dex" "${classes[@]}"
(cd "$work/dex" && zip -q "$work/unsigned.apk" classes.dex)
"$build_tools/zipalign" -f 4 "$work/unsigned.apk" "$work/aligned.apk"

key="${ANDROID_DEBUG_KEYSTORE:-$HOME/.android/debug.keystore}"
if [[ ! -f "$key" ]]; then
  mkdir -p "$(dirname "$key")"
  keytool -genkeypair -keystore "$key" -storepass android -keypass android \
    -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 \
    -dname 'CN=Android Debug,O=Android,C=US' >/dev/null 2>&1
fi
"$build_tools/apksigner" sign --ks "$key" --ks-key-alias androiddebugkey \
  --ks-pass pass:android --key-pass pass:android --out "$output" "$work/aligned.apk"
"$build_tools/apksigner" verify --verbose "$output"
"$build_tools/zipalign" -c 4 "$output"
printf 'APK: %s\n' "$output"
