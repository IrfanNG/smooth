#!/usr/bin/env bash
# Sets up automatic background sync of VPS AI usage (Antigravity `agy` + Codex)
# into Smooth for macOS via SSH + LaunchAgent (every 2 minutes).
#
# Usage:
#   ./scripts/setup-vps-sync.sh                      # defaults to hermes@43.160.244.99
#   ./scripts/setup-vps-sync.sh user@my-vps.example  # custom SSH host
#   ./scripts/setup-vps-sync.sh --uninstall          # remove LaunchAgent & sync script
set -euo pipefail

LABEL="com.irfanng.smooth.vps-sync"
PLIST_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$PLIST_DIR/$LABEL.plist"
SMOOTH_DIR="$HOME/Library/Application Support/Smooth"
SYNC_SCRIPT="$SMOOTH_DIR/sync-vps-ai.sh"
OUT_JSON="$SMOOTH_DIR/vps-ai-limits.json"
CONFIG_JSON="$SMOOTH_DIR/config.json"
LOG_FILE="$SMOOTH_DIR/vps-sync.log"
REMOTE_CMD="/home/hermes/bin/smooth-vps-ai-export.py"
DEFAULT_HOST="hermes@43.160.244.99"

if [[ "${1:-}" == "--uninstall" || "${1:-}" == "uninstall" ]]; then
    launchctl bootout "gui/$(id -u)" "$PLIST_PATH" 2>/dev/null || launchctl unload "$PLIST_PATH" 2>/dev/null || true
    rm -f "$PLIST_PATH" "$SYNC_SCRIPT" "$OUT_JSON" "$LOG_FILE"
    echo "Removed Smooth VPS AI sync LaunchAgent ($LABEL)."
    exit 0
fi

VPS_HOST="${1:-$DEFAULT_HOST}"
mkdir -p "$SMOOTH_DIR" "$PLIST_DIR"

# 1. Write the lightweight sync script run by launchd every 120s
cat > "$SYNC_SCRIPT" <<EOF
#!/usr/bin/env bash
set -euo pipefail
HOST="${VPS_HOST}"
OUT="${OUT_JSON}"
TMP="\${OUT}.tmp.\$\$"
trap 'rm -f "\$TMP"' EXIT

ssh -o BatchMode=yes -o ConnectTimeout=6 -o ServerAliveInterval=5 "\$HOST" "${REMOTE_CMD}" > "\$TMP"

if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); assert isinstance(d.get("accounts"), list)' "\$TMP"
else
    grep -q '"accounts"' "\$TMP"
fi

mv -f "\$TMP" "\$OUT"
EOF
chmod +x "$SYNC_SCRIPT"

# 2. Register vps-ai-limits.json inside Smooth's config.json ai.sources (non-destructive)
CONFIG_UPDATED=0
if command -v python3 >/dev/null 2>&1; then
    STATUS_OUT="$(python3 - "$CONFIG_JSON" "$OUT_JSON" <<'PYEOF'
import json, os, sys

cfg_path, out_path = sys.argv[1], sys.argv[2]
data = {}
if os.path.isfile(cfg_path):
    try:
        with open(cfg_path, "r", encoding="utf-8") as f:
            loaded = json.load(f)
            if isinstance(loaded, dict):
                data = loaded
    except Exception:
        data = {}

ai = data.get("ai")
if not isinstance(ai, dict):
    ai = {}
sources = ai.get("sources")
if not isinstance(sources, list):
    sources = []

if out_path not in sources:
    sources.append(out_path)
    ai["sources"] = sources
    data["ai"] = ai
    os.makedirs(os.path.dirname(cfg_path), exist_ok=True)
    tmp = cfg_path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
    os.replace(tmp, cfg_path)
    print("UPDATED")
else:
    print("EXISTS")
PYEOF
)"
    if [[ "$STATUS_OUT" == "UPDATED" ]]; then
        CONFIG_UPDATED=1
        echo "Registered source in ${CONFIG_JSON}"
    else
        echo "Source already registered in ${CONFIG_JSON}"
    fi
fi

# 3. Install & load macOS LaunchAgent (runs at login + every 120s, low-priority background)
cat > "$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>${SYNC_SCRIPT}</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>StartInterval</key>
    <integer>120</integer>
    <key>ProcessType</key>
    <string>Background</string>
    <key>LowPriorityIO</key>
    <true/>
    <key>StandardErrorPath</key>
    <string>${LOG_FILE}</string>
</dict>
</plist>
EOF

launchctl bootout "gui/$(id -u)" "$PLIST_PATH" 2>/dev/null || launchctl unload "$PLIST_PATH" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST_PATH" 2>/dev/null || launchctl load "$PLIST_PATH"

echo "Testing initial sync from ${VPS_HOST}..."
if "$SYNC_SCRIPT"; then
    echo "Sync OK -> ${OUT_JSON}"
    if command -v python3 >/dev/null 2>&1; then
        python3 - "$OUT_JSON" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
for acc in d.get("accounts", []):
    wins = ", ".join(f"{w.get('label') or 'window'}: {w.get('used')}% used" for w in acc.get("windows", []))
    print(f"  - {acc.get('name')}: {wins}")
PYEOF
    fi
    if [[ "$CONFIG_UPDATED" == "1" && -d "/Applications/Smooth.app" ]]; then
        if pgrep -x Smooth >/dev/null 2>&1; then
            echo "Reloading Smooth to pick up new AI source..."
            killall Smooth 2>/dev/null || true
            sleep 1
            open /Applications/Smooth.app
        fi
    fi
    echo "LaunchAgent active (auto-syncs every 2 min)."
else
    echo "Initial sync failed. Make sure passwordless SSH works:"
    echo "  ssh ${VPS_HOST} true"
    echo "If it asks for a password, run: ssh-copy-id ${VPS_HOST}"
    exit 1
fi
