// Copyright (C) 2026-2027 Zexshia
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
// http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

//! Smart Thermal Guard: monitors device temperature during Performance sessions
//! and dynamically steps down CPU ceilings before thermal runaway, without
//! permanently mutating `config.json`.

use crate::core::{
    DaemonContext, ProfileMode, THERMAL_CAP_FILE, THERMAL_GUARD_APP, THERMAL_GUARD_FILE,
};
use crate::fileops;
use crate::shell::systemv;
use crate::sysprop::set;
use crate::util::notify;
use crate::{IS_FALSE, IS_TRUE, log_info, log_warn};

use std::fs;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

const CHECK_INTERVAL_MS: u64 = 5_000;
const HYSTERESIS_C: i32 = 3;
const STEP_DOWN_PCT: &str = "75";

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

fn parse_temp_celsius(raw: &str) -> Option<i32> {
    let val = raw.trim().parse::<i32>().ok()?;
    let c = if val >= 1_000 {
        val / 1_000
    } else if val >= 150 {
        val / 10
    } else {
        val
    };
    if (15..=95).contains(&c) {
        Some(c)
    } else {
        None
    }
}

fn discover_sensor_path() -> Option<String> {
    const BATT_SYSFS: &str = "/sys/class/power_supply/battery/temp";
    if let Ok(raw) = fs::read_to_string(BATT_SYSFS) {
        if parse_temp_celsius(&raw).is_some() {
            return Some(BATT_SYSFS.to_string());
        }
    }

    let mut skin_fallback: Option<String> = None;
    for i in 0..48 {
        let type_path = format!("/sys/class/thermal/thermal_zone{i}/type");
        let temp_path = format!("/sys/class/thermal/thermal_zone{i}/temp");
        let Ok(tz_type) = fs::read_to_string(&type_path) else {
            continue;
        };
        let tz_lower = tz_type.trim().to_ascii_lowercase();
        let Ok(raw_temp) = fs::read_to_string(&temp_path) else {
            continue;
        };
        if parse_temp_celsius(&raw_temp).is_none() {
            continue;
        }
        if tz_lower.contains("batt") || tz_lower.contains("battery") {
            return Some(temp_path);
        }
        if skin_fallback.is_none()
            && (tz_lower.contains("skin")
                || tz_lower.contains("quiet")
                || tz_lower.contains("board"))
        {
            skin_fallback = Some(temp_path);
        }
    }
    skin_fallback
}

fn read_device_temp_c(ctx: &mut DaemonContext) -> Option<i32> {
    if !ctx.thermal_guard.sensor_scanned {
        ctx.thermal_guard.sensor_scanned = true;
        ctx.thermal_guard.cached_sensor_path = discover_sensor_path();
        if let Some(ref p) = ctx.thermal_guard.cached_sensor_path {
            log_info!("thermal_guard", "sensor selected path={}", p);
        } else {
            log_warn!("thermal_guard", "no battery/skin thermal sensor found");
        }
    }
    let path = ctx.thermal_guard.cached_sensor_path.as_deref()?;
    let raw = fs::read_to_string(path).ok()?;
    parse_temp_celsius(&raw)
}

fn publish_status(active: bool, temp_c: i32) {
    let payload = format!("{} {}\n", if active { 1 } else { 0 }, temp_c);
    let _ = fileops::write_string(THERMAL_GUARD_FILE, &payload);
    if Path::new("/data/data/zx.xcaxs/API").is_dir() {
        let _ = fileops::write_string(THERMAL_GUARD_APP, &payload);
    }
}

fn restore_litemode_prop(ctx: &DaemonContext) {
    let val = if IS_TRUE!(ctx.opts_perf_lite_mode()) {
        "1"
    } else if IS_FALSE!(ctx.opts_perf_lite_mode()) {
        "0"
    } else if ctx.config.cpu_limit {
        "1"
    } else {
        "0"
    };
    set("sys.xcaxs.litemode", val);
}

/// Immediately release any temporary thermal step-down ceiling. Safe to call repeatedly.
pub fn clear_thermal_guard(ctx: &mut DaemonContext) {
    let was_active = ctx.thermal_guard.active;
    ctx.thermal_guard.active = false;
    fileops::remove_file_best_effort(THERMAL_CAP_FILE);
    if was_active {
        restore_litemode_prop(ctx);
        publish_status(false, ctx.thermal_guard.last_temp_c);
        log_info!(
            "thermal_guard",
            "step-down cleared temp={}C",
            ctx.thermal_guard.last_temp_c
        );
    }
}

/// Periodic daemon-loop tick for Smart Thermal Guard.
pub fn tick_smart_thermal_guard(ctx: &mut DaemonContext) {
    if !ctx.is_initialize_complete {
        return;
    }

    let now = now_ms();
    if now.saturating_sub(ctx.thermal_guard.last_check_ms) < CHECK_INTERVAL_MS {
        return;
    }
    ctx.thermal_guard.last_check_ms = now;

    if let Some(temp_c) = read_device_temp_c(ctx) {
        if temp_c != ctx.thermal_guard.last_temp_c {
            ctx.thermal_guard.last_temp_c = temp_c;
            publish_status(ctx.thermal_guard.active, temp_c);
        }
    } else {
        return;
    }

    if !ctx.config.smart_thermal_guard || ctx.profile.cur_mode != ProfileMode::PerformanceProfile {
        if ctx.thermal_guard.active {
            clear_thermal_guard(ctx);
        }
        return;
    }

    let thresh = (ctx.config.smart_thermal_threshold_c as i32).clamp(38, 55);
    let resume_thresh = thresh - HYSTERESIS_C;
    let temp_c = ctx.thermal_guard.last_temp_c;

    if temp_c >= thresh && !ctx.thermal_guard.active {
        ctx.thermal_guard.active = true;
        let _ = fileops::write_string(THERMAL_CAP_FILE, &format!("{STEP_DOWN_PCT}\n"));
        set("sys.xcaxs.litemode", "1");
        let _ = systemv("sys.xcaxs-profilesettings applyfreqbalance");
        publish_status(true, temp_c);
        log_info!(
            "thermal_guard",
            "engaged temp={}C threshold={}C cap={}%",
            temp_c,
            thresh,
            STEP_DOWN_PCT
        );
        notify(
            "Thermal Guard",
            &format!("Temp {temp_c}°C reached {thresh}°C — stepping down clocks"),
            false,
            0,
            None,
        );
    } else if temp_c <= resume_thresh && ctx.thermal_guard.active {
        clear_thermal_guard(ctx);
        let _ = systemv("sys.xcaxs-profilesettings applyfreqgame");
        log_info!(
            "thermal_guard",
            "released temp={}C resume_threshold={}C",
            temp_c,
            resume_thresh
        );
        notify(
            "Thermal Guard",
            &format!("Cooled to {temp_c}°C — restored performance clocks"),
            false,
            0,
            None,
        );
    }
}
