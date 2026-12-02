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

    resetprop | awk -F'[][]' '/persist\.sys\.azenith/ {print $2}' | while read -r prop; do
        resetprop -p --delete "$prop"
    done

    for prop in sys.xcaxs.state sys.xcaxs.service sys.xcaxs.litemode; do
        resetprop --delete "$prop" 2>/dev/null
    done

    for prop in persist.sys.rianixia.learning_enabled persist.sys.rianixia.thermalcore-bigdata.path; do
        resetprop -p --delete "$prop"
    done

    # Wait for PackageManager before uninstalling
    until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 2; done
    pm uninstall zx.xcaxs >/dev/null 2>&1

    rm -rf \
        "/data/adb/.config/XCaxs" \
        "/data/XCaxs" \
        "/data/data/zx.xcaxs"

    for dir in "/data/adb/ap/bin" "/data/adb/ksu/bin"; do
        rm -rf "$dir/zx"
        [ -d "$dir" ] && find "$dir" -name "sys.xcaxs-*" -exec rm -f {} +
    done
}

if [ -f /data/adb/modules/XCaxs/disable ]; then
    cat /data/adb/modules/XCaxs/module.prop.orig > /data/adb/modules/XCaxs/module.prop
    rm /data/adb/service.d/.xcaxs_cleanup.sh
elif [ ! -d /data/adb/modules/XCaxs ]; then
    cleanup_modules
    rm /data/adb/service.d/.xcaxs_cleanup.sh
fi
