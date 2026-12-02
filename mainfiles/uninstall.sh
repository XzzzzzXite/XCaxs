#!/system/bin/sh

#
# Copyright (C) 2026-2027 Zexshia
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#

q_term() {
    for p in $(/system/bin/toybox pidof "$1" 2>/dev/null); do
        kill -TERM "$p" 2>/dev/null
    done
}

q_kill() {
    pkill -9 -f "$1" 2>/dev/null
}

# Give archdaemon a brief window to restore resolution, DND, renderer, and bypass state cleanly
q_term sys.xcaxs-service
i=0
while [ "$i" -lt 20 ]; do
    [ -z "$(/system/bin/toybox pidof sys.xcaxs-service 2>/dev/null)" ] && break
    sleep 0.1
    i=$((i + 1))
done

q_kill sys.xcaxs-rianixiathermalcore
q_kill sys.xcaxs-service
q_kill sys.xcaxs-appmonitoring

# Fallback recovery if bypass charging or DND remained active
BIN_SVC="/data/adb/modules/XCaxs/system/bin/sys.xcaxs-service"
[ -x "$BIN_SVC" ] && "$BIN_SVC" --restorepending >/dev/null 2>&1
if [ -f "/data/adb/.config/XCaxs/daemon_state" ] && grep -q "dnd_enabled=1" "/data/adb/.config/XCaxs/daemon_state" && grep -q "saved_zen_mode=0" "/data/adb/.config/XCaxs/daemon_state"; then
    cmd notification set_dnd off >/dev/null 2>&1
fi

resetprop | awk -F'[][]' '/persist\.sys\.(azenith|xcaxs)/ {print $2}' | while read -r prop; do
    resetprop -p --delete "$prop" 2>/dev/null
done

for prop in sys.xcaxs.state sys.xcaxs.service sys.xcaxs.litemode; do
    resetprop --delete "$prop" 2>/dev/null
done

for prop in \
    persist.sys.rynx.learning_enabled \
    persist.sys.rynx.thermalcore-bigdata.path \
    persist.sys.rianixia.learning_enabled \
    persist.sys.rianixia.thermalcore-bigdata.path \
    persist.vendor.display.refresh_rate \
    persist.sys.display.refresh_rate; do
    resetprop -p --delete "$prop" 2>/dev/null
done

rm -rf \
    "/data/adb/.config/XCaxs" \
    "/data/XCaxs" \
    "/data/data/zx.xcaxs" \
    "/cache/sys" \
    "/cache/proc"
rm -f \
    "/data/local/tmp/XCaxs_install.apk" \
    "/data/local/tmp/install_log.txt" \
    "/data/local/tmp/action_install_log.txt"

[ -d "/data/adb/modules/XCaxs" ] && : > "/data/adb/modules/XCaxs/remove"

for dir in "/data/adb/ap/bin" "/data/adb/ksu/bin"; do
    if [ -d "$dir" ]; then
        [ -e "$dir/zx" ] || [ -L "$dir/zx" ] && rm -f "$dir/zx"
        find "$dir" -maxdepth 1 -name "sys.xcaxs-*" -exec rm -f {} +
    fi
done

pm uninstall zx.xcaxs >/dev/null 2>&1 &

