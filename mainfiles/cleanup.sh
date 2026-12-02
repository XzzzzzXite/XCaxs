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

cleanup_modules() {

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

    # Wait for PackageManager before uninstalling
    until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 2; done
    if [ -f "/data/adb/.config/XCaxs/daemon_state" ] && grep -q "dnd_enabled=1" "/data/adb/.config/XCaxs/daemon_state" && grep -q "saved_zen_mode=0" "/data/adb/.config/XCaxs/daemon_state"; then
        cmd notification set_dnd off >/dev/null 2>&1
    fi
    pm uninstall zx.xcaxs >/dev/null 2>&1

    rm -rf \
        "/data/adb/.config/XCaxs" \
        "/data/XCaxs" \
        "/data/data/zx.xcaxs" \
        "/cache/sys" \
        "/cache/proc"

    for dir in "/data/adb/ap/bin" "/data/adb/ksu/bin"; do
        if [ -d "$dir" ]; then
            rm -f "$dir/zx"
            find "$dir" -maxdepth 1 -name "sys.xcaxs-*" -exec rm -f {} +
        fi
    done
}

if [ -f /data/adb/modules/XCaxs/disable ]; then
    if [ -f /data/adb/modules/XCaxs/module.prop.orig ] && ! grep -q "anti-bootloop triggered" /data/adb/modules/XCaxs/module.prop 2>/dev/null; then
        cat /data/adb/modules/XCaxs/module.prop.orig > /data/adb/modules/XCaxs/module.prop
    fi
elif [ ! -d /data/adb/modules/XCaxs ]; then
    cleanup_modules
    rm -f /data/adb/service.d/.xcaxs_cleanup.sh
fi
