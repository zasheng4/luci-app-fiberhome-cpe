#!/bin/sh
set -eu
cd "$(dirname "$0")"
if [ "$(id -u)" != 0 ]; then exec unshare -Ur sh ./build-apk.sh; fi
apktool=${APKTOOL:-apk}
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -R root/. "$stage/"
mv "$stage/www/luci-static/resources/view/fiberhome.js" "$stage/www/luci-static/resources/view/fiberhome_v311.js"
mkdir -p "$stage/usr/share/fiberhome" dist
mv "$stage/etc/config/fiberhome" "$stage/usr/share/fiberhome/defaults"
rmdir "$stage/etc/config"
chmod 755 "$stage"
chmod -R go-w "$stage"
"$apktool" mkpkg --no-xattrs --info name:luci-app-fiberhome-cpe --info version:3.1.1-r1 \
 --info arch:aarch64_cortex-a53 --info 'description:FiberHome LG6121F scheduling and radio telemetry for LuCI' \
 --info 'depends:luci-base rpcd-mod-ucode ucode ucode-mod-fs ucode-mod-uci curl' \
 --files "$stage" --script post-install:packaging/post --script post-upgrade:packaging/post \
 --script pre-deinstall:packaging/pre --script post-deinstall:packaging/after \
 --output dist/luci-app-fiberhome-cpe-3.1.1-r1.apk
cd dist
sha256sum luci-app-fiberhome-cpe-3.1.1-r1.apk > SHA256SUMS
