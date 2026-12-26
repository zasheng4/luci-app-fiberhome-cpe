#!/bin/sh
set -eu
[ ! -e /var/run/fhcell/busy ] && [ ! -e /var/run/fhcell/request ] || { echo '请在任务结束后卸载'; exit 1; }
apk del --no-network luci-app-fiberhome-cpe
echo '配置与凭据保留在 /etc/config/fiberhome。卸载不会更改 CPE 的锁定状态。'
