#!/usr/bin/env python3
"""Export VPS AI usage (Antigravity `agy` + Codex CLI + Claude Code) in Smooth's JSON format.

Usage:
  smooth-vps-ai-export.py                     # prints Smooth JSON to stdout (and saves local cache)
  smooth-vps-ai-export.py --set-agy 35 [18]   # calibrates Antigravity 5h% (and optional 7d%) from /usage
"""
import argparse
import json
import os
import time
from pathlib import Path

HOME = Path.home()
STATE_DIR = HOME / ".local" / "share" / "smooth"
AGY_CALIB_FILE = STATE_DIR / "agy-calibration.json"
CACHE_OUT_FILE = STATE_DIR / "vps-ai-limits.json"

FIVE_HOURS = 5 * 3600
SEVEN_DAYS = 7 * 86400
DEFAULT_5H_BUDGET = 45.0
DEFAULT_7D_BUDGET = 450.0


def parse_timestamp(val):
    if isinstance(val, (int, float)):
        return int(val / 1000) if val > 1e11 else int(val)
    if isinstance(val, str) and val:
        s = val.strip()
        try:
            # Handle ISO-8601 timestamps like 2027-01-01T12:34:56.789Z
            from datetime import datetime, timezone
            if s.endswith("Z"):
                s = s[:-1] + "+00:00"
            dt = datetime.fromisoformat(s)
            if dt.tzinfo is None:
                dt = dt.replace(tzinfo=timezone.utc)
            return int(dt.timestamp())
        except Exception:
            return None
    return None


def collect_agy_timestamps(now: int):
    cutoff = now - SEVEN_DAYS
    ts_list = []

    for root in [HOME / ".gemini" / "antigravity-cli", HOME / ".gemini" / "antigravity"]:
        hist = root / "history.jsonl"
        if hist.is_file():
            try:
                lines = hist.read_text(encoding="utf-8", errors="ignore").splitlines()
                for line in lines[-2000:]:
                    if not line.strip():
                        continue
                    try:
                        obj = json.loads(line)
                    except Exception:
                        continue
                    t = parse_timestamp(obj.get("timestamp") or obj.get("createdAt") or obj.get("time"))
                    if t and cutoff <= t <= now + 120:
                        ts_list.append(t)
            except Exception:
                pass
    return sorted(ts_list)


def load_agy_calibration():
    if not AGY_CALIB_FILE.is_file():
        return None
    try:
        return json.loads(AGY_CALIB_FILE.read_text(encoding="utf-8"))
    except Exception:
        return None


def save_agy_calibration(used_5h: float, used_7d, now: int):
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    ts = collect_agy_timestamps(now)
    turns_5h = sum(1 for t in ts if t >= now - FIVE_HOURS)
    turns_7d = len(ts)
    data = {
        "calibrated_at": now,
        "used_5h": max(0.0, min(100.0, float(used_5h))),
        "used_7d": max(0.0, min(100.0, float(used_7d))) if used_7d is not None else None,
        "turns_5h_at_calib": turns_5h,
        "turns_7d_at_calib": turns_7d,
        "resets_5h": now + FIVE_HOURS,
        "resets_7d": now + SEVEN_DAYS,
    }
    AGY_CALIB_FILE.write_text(json.dumps(data, indent=2), encoding="utf-8")
    return data


def build_antigravity_account(now: int):
    ag_dir = HOME / ".gemini" / "antigravity-cli"
    ag_dir2 = HOME / ".gemini" / "antigravity"
    if not ag_dir.exists() and not ag_dir2.exists():
        return None

    ts = collect_agy_timestamps(now)
    recent_5h = [t for t in ts if t >= now - FIVE_HOURS]
    recent_7d = ts

    calib = load_agy_calibration()
    if calib and calib.get("calibrated_at", 0) > now - SEVEN_DAYS:
        cal_at = int(calib["calibrated_at"])
        extra_5h = sum(1 for t in recent_5h if t > cal_at)
        extra_7d = sum(1 for t in recent_7d if t > cal_at)

        # If 5h window rolled past reset, fall back to pure rolling count
        resets_5h = int(calib.get("resets_5h", 0))
        if resets_5h > now:
            used_5h = min(100.0, float(calib["used_5h"]) + (extra_5h / DEFAULT_5H_BUDGET) * 100.0)
        else:
            used_5h = min(100.0, (len(recent_5h) / DEFAULT_5H_BUDGET) * 100.0)
            resets_5h = (recent_5h[0] + FIVE_HOURS) if recent_5h else 0

        if calib.get("used_7d") is not None and int(calib.get("resets_7d", 0)) > now:
            used_7d = min(100.0, float(calib["used_7d"]) + (extra_7d / DEFAULT_7D_BUDGET) * 100.0)
            resets_7d = int(calib["resets_7d"])
        else:
            used_7d = min(100.0, (len(recent_7d) / DEFAULT_7D_BUDGET) * 100.0)
            resets_7d = (recent_7d[0] + SEVEN_DAYS) if recent_7d else 0

        p5 = "prompt" if len(recent_5h) == 1 else "prompts"
        p7 = "prompt" if len(recent_7d) == 1 else "prompts"
        label_5h = f"Session 5h ({len(recent_5h)} {p5})"
        label_7d = f"Weekly ({len(recent_7d)} {p7})"
    else:
        used_5h = min(100.0, (len(recent_5h) / DEFAULT_5H_BUDGET) * 100.0)
        used_7d = min(100.0, (len(recent_7d) / DEFAULT_7D_BUDGET) * 100.0)
        resets_5h = (recent_5h[0] + FIVE_HOURS) if recent_5h else 0
        resets_7d = (recent_7d[0] + SEVEN_DAYS) if recent_7d else 0
        p5 = "prompt" if len(recent_5h) == 1 else "prompts"
        p7 = "prompt" if len(recent_7d) == 1 else "prompts"
        label_5h = f"5h est. ({len(recent_5h)} {p5})"
        label_7d = f"7d est. ({len(recent_7d)} {p7})"

    return {
        "name": "Antigravity (VPS)",
        "seen": now,
        "windows": [
            {
                "label": label_5h,
                "used": round(used_5h, 1),
                "of": 100,
                "resets_at": resets_5h,
                "minutes": 300,
            },
            {
                "label": label_7d,
                "used": round(used_7d, 1),
                "of": 100,
                "resets_at": resets_7d,
                "minutes": 10080,
            },
        ],
    }


def build_codex_account(now: int):
    codex_dir = Path(os.environ.get("CODEX_HOME", str(HOME / ".codex"))) / "sessions"
    if not codex_dir.is_dir():
        return None

    files = []
    for p in codex_dir.rglob("*.jsonl"):
        try:
            files.append((p.stat().st_mtime, p))
        except Exception:
            pass
    files.sort(key=lambda x: x[0], reverse=True)

    for mtime, path in files[:12]:
        try:
            lines = path.read_text(encoding="utf-8", errors="ignore").splitlines()
        except Exception:
            continue
        for line in reversed(lines):
            if "rate_limits" not in line:
                continue
            try:
                obj = json.loads(line)
            except Exception:
                continue
            if obj.get("type") and obj.get("type") != "event_msg":
                continue
            payload = obj.get("payload") or {}
            if isinstance(payload, dict) and payload.get("type") and payload.get("type") != "token_count":
                continue
            limits = (payload.get("rate_limits") if isinstance(payload, dict) else None) or obj.get("rate_limits")
            if not isinstance(limits, dict):
                continue
            limit_id = limits.get("limit_id")
            if limit_id and limit_id != "codex":
                continue

            seen = parse_timestamp(obj.get("timestamp")) or int(mtime)
            windows = []
            for key, default_mins in [("primary", 300), ("secondary", 10080)]:
                w = limits.get(key)
                if not isinstance(w, dict):
                    continue
                used = w.get("used_percent")
                if used is None:
                    used = w.get("usedPercent")
                if used is None:
                    continue
                mins = w.get("window_minutes") or default_mins
                resets = (
                    parse_timestamp(w.get("resets_at"))
                    or parse_timestamp(w.get("resetsAt"))
                    or parse_timestamp(w.get("reset_at"))
                )
                if not resets and w.get("resets_in_seconds") is not None:
                    resets = seen + int(w["resets_in_seconds"])
                mins_int = int(mins)
                if mins_int > 20 * 1440:
                    w_label = "Monthly"
                elif mins_int >= 5 * 1440:
                    w_label = "Weekly"
                elif mins_int <= 8 * 60:
                    w_label = "Session (5h)"
                else:
                    w_label = ""
                windows.append({
                    "label": w_label,
                    "used": round(max(0.0, min(100.0, float(used))), 1),
                    "of": 100,
                    "resets_at": resets or 0,
                    "minutes": mins_int,
                })
            if windows:
                return {"name": "Codex (VPS)", "seen": seen, "windows": windows}
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--set-agy", nargs="+", type=float, metavar="PCT",
                    help="Calibrate Antigravity used percentage: --set-agy <5h_used%%> [7d_used%%]")
    args = ap.parse_args()

    now = int(time.time())
    if args.set_agy:
        used_5h = args.set_agy[0]
        used_7d = args.set_agy[1] if len(args.set_agy) > 1 else None
        save_agy_calibration(used_5h, used_7d, now)

    accounts = []
    ag = build_antigravity_account(now)
    if ag:
        accounts.append(ag)
    cx = build_codex_account(now)
    if cx:
        accounts.append(cx)

    payload = {"accounts": accounts}
    out_text = json.dumps(payload, indent=2)

    STATE_DIR.mkdir(parents=True, exist_ok=True)
    CACHE_OUT_FILE.write_text(out_text, encoding="utf-8")
    print(out_text)


if __name__ == "__main__":
    main()
