#!/bin/bash
set -e
cd "$(dirname "$0")"
rm -rf build Payload GUSTAVO_XTREAMING_unsigned.ipa
xcodebuild -project GustavoXtreaming.xcodeproj -target GustavoXtreaming -configuration Release -sdk iphoneos -derivedDataPath "$PWD/build" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" clean build
APP=$(find build -path '*Release-iphoneos/GustavoXtreaming.app' -type d | head -1)
test -n "$APP"
mkdir Payload
cp -R "$APP" Payload/
zip -qry GUSTAVO_XTREAMING_unsigned.ipa Payload
echo "Gerado: $PWD/GUSTAVO_XTREAMING_unsigned.ipa"
