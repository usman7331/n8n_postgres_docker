#!/usr/bin/env bash
# Remove the auto-update LaunchAgent installed by install-launchd.sh.
set -euo pipefail

LABEL="com.local.n8n.autoupdate"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
UID_NUM="$(id -u)"

launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
rm -f "$PLIST"
echo "Removed: $PLIST"
