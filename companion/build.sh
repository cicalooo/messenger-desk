#!/usr/bin/env bash
# Build companion/build/companion.apk without Gradle (aapt2 + javac + d8 + apksigner).
set -euo pipefail
cd "$(dirname "$0")"

SDK=${ANDROID_HOME:-$HOME/Android/Sdk}
BT=$SDK/build-tools/37.0.0
JAR=$SDK/platforms/android-37.2/android.jar
OUT=build

rm -rf "$OUT"
mkdir -p "$OUT/classes"
"$BT/aapt2" link -o "$OUT/unsigned.apk" --manifest AndroidManifest.xml -I "$JAR"
javac -Xlint:-options --release 17 -classpath "$JAR" -d "$OUT/classes" $(find src -name '*.java')
"$BT/d8" --release --min-api 34 --lib "$JAR" --output "$OUT" $(find "$OUT/classes" -name '*.class')
(cd "$OUT" && zip -q unsigned.apk classes.dex)
"$BT/zipalign" -f -P 16 4 "$OUT/unsigned.apk" "$OUT/aligned.apk"

# Local signing key, created once (git-ignored)
[[ -f debug.keystore ]] || keytool -genkeypair -keystore debug.keystore -storepass android \
    -keypass android -alias companion -keyalg RSA -keysize 2048 -validity 10000 -dname CN=msgrdesk
"$BT/apksigner" sign --ks debug.keystore --ks-pass pass:android --out "$OUT/companion.apk" "$OUT/aligned.apk"
"$BT/apksigner" verify "$OUT/companion.apk"
echo "built $PWD/$OUT/companion.apk"
