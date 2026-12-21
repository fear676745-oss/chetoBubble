#!/usr/bin/env bash
set -euo pipefail
IN="${1:?usage: ./build.sh <decrypted.ipa> [out.ipa]}"
OUT="${2:-PoolCheat.ipa}"
W="$(mktemp -d)"; export DOBBY="$W/Dobby"
git clone -q --depth 1 https://github.com/jmpews/Dobby.git "$DOBBY"
cmake -S "$DOBBY" -B "$DOBBY/build" -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_ARCHITECTURES="arm64;arm64e" \
  -DCMAKE_OSX_SYSROOT="$(xcrun --sdk iphoneos --show-sdk-path)" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DCMAKE_BUILD_TYPE=Release \
  -DDOBBY_GENERATE_SHARED=OFF -DDOBBY_DEBUG=OFF >/dev/null
make -C "$DOBBY/build" -j"$(sysctl -n hw.ncpu)" >/dev/null
mkdir -p Deps
curl -sL https://raw.githubusercontent.com/facebook/fishhook/main/fishhook.c -o Deps/fishhook.c
curl -sL https://raw.githubusercontent.com/facebook/fishhook/main/fishhook.h -o Deps/fishhook.h
make clean >/dev/null 2>&1 || true
make package FINALPACKAGE=1
DYLIB="$(find .theos -name 'PoolCheat.dylib' | head -1)"
unzip -q "$IN" -d "$W/in"
APP="$(find "$W/in/Payload" -maxdepth 1 -name '*.app' | head -1)"
cp -R "$APP" "$W/app.app"; APP="$W/app.app"
find "$APP" -name _CodeSignature -type d -exec rm -rf {} + 2>/dev/null || true
pip3 install -q azule
azule -i "$APP/UnityFramework.framework/UnityFramework" -f "$DYLIB"
BID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
cat > "$W/e.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>application-identifier</key><string>$BID</string>
<key>com.apple.developer.team-identifier</key><string>0000000000</string>
<key>get-task-allow</key><true/><key>platform-application</key><true/>
<key>com.apple.private.security.no-container</key><true/></dict></plist>
EOF
find "$APP" -type f -exec sh -c 'file "$1" | grep -q Mach-O && ldid -S"$2" "$1" || true' _ {} "$W/e.plist" \;
ldid -S"$W/e.plist" "$APP/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Info.plist")"
mkdir -p "$W/p/Payload"; mv "$APP" "$W/p/Payload/"
( cd "$W/p" && zip -qry "$OLDPWD/$OUT" Payload )
echo "built $OUT"