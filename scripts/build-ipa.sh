#!/bin/sh
# 编一个没签名的安装包：build/Awe.ipa。要 Xcode 27.1 以上和 xcodegen
# 编译结果按内容存在 build/cache，没改过的下次直接取
set -e
cd "$(dirname "$0")/.."
xcodegen generate -q
xcodebuild -project Awe.xcodeproj -scheme Awe -configuration Release -destination "generic/platform=iOS" \
  -derivedDataPath build/derived CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO \
  COMPILATION_CACHE_ENABLE_CACHING=YES COMPILATION_CACHE_CAS_PATH="$PWD/build/cache" -quiet build
expected_version=$(sed -n 's/^[[:space:]]*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)
expected_build=$(sed -n 's/^[[:space:]]*CURRENT_PROJECT_VERSION: "\(.*\)"/\1/p' project.yml)
expected_bundle=$(sed -n 's/^[[:space:]]*PRODUCT_BUNDLE_IDENTIFIER: "\(.*\)"/\1/p' project.yml)
rm -rf build/Payload build/Awe.ipa
mkdir build/Payload
cp -R build/derived/Build/Products/Release-iphoneos/Awe.app build/Payload/
(cd build && zip -qry Awe.ipa Payload && rm -r Payload)

plist=$(mktemp)
trap 'rm -f "$plist"' EXIT HUP INT TERM
unzip -p build/Awe.ipa Payload/Awe.app/Info.plist > "$plist"
for pair in \
  "CFBundleShortVersionString:$expected_version" \
  "CFBundleVersion:$expected_build" \
  "CFBundleIdentifier:$expected_bundle"
do
  key=${pair%%:*}
  expected=${pair#*:}
  actual=$(/usr/libexec/PlistBuddy -c "Print :$key" "$plist")
  [ "$actual" = "$expected" ] || {
    echo "::error::$key is $actual; expected $expected"
    exit 1
  }
done
echo "build/Awe.ipa"
