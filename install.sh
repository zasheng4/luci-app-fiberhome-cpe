#!/bin/sh
set -eu
cd "$(dirname "$0")"
cd dist
sha256sum -c SHA256SUMS
[ ! -e /var/run/fhcell/busy ] && [ ! -e /var/run/fhcell/request ] || { echo '请在任务结束后安装'; exit 1; }
apk add --no-network --allow-untrusted ./luci-app-fiberhome-cpe-3.1.1-r1.apk
sleep 5
ubus list fiberhome
if [ "$(uci -q get fiberhome.main.power)" = 0 ]; then echo disabled; else /etc/init.d/fiberhome status; fi
