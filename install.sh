#!/usr/bin/env bash
# install.sh: install calsync for the current user (no root needed).
#
# Usage:
#   ./install.sh             install, including a Taskwarrior sync after each import
#   ./install.sh --no-sync   install without the sync step (use this if you
#                            already sync Taskwarrior some other way)
#   ./install.sh --help
#
# What goes where:
#   ~/.local/bin/calsync                    the script
#   ~/.local/share/calsync/venv/            private Python environment
#   ~/.config/calsync/config.toml           your config (created once, never overwritten)
#   ~/.config/systemd/user/calsync.service  runs calsync, then `task sync` (unless --no-sync)
#   ~/.config/systemd/user/calsync.timer    runs the service hourly and 2 min after login
#   ~/.taskrc (via `task config`)           calkey UDA, meeting urgency and color
#
# The systemd files are user units. Manage them with `systemctl --user`, e.g.
#   systemctl --user list-timers calsync.timer
#   journalctl --user -u calsync.service
#
# Safe to run again to upgrade. Rerunning with or without --no-sync switches
# the sync step off or on.
set -euo pipefail

sync=1
for arg in "$@"; do
    case "$arg" in
        --no-sync) sync=0 ;;
        -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/, ""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
        *) echo "install.sh: unknown option: $arg (try --help)" >&2; exit 2 ;;
    esac
done

here="$(cd "$(dirname "$0")" && pwd)"
venv="$HOME/.local/share/calsync/venv"
units="$HOME/.config/systemd/user"
config="$HOME/.config/calsync/config.toml"

# ---- requirements
fail() { echo "install.sh: $*" >&2; exit 1; }
command -v python3 >/dev/null || fail "python3 not found"
python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))' \
    || fail "Python 3.11 or newer is required"
task_bin="$(command -v task)" || fail "Taskwarrior (task) not found"
command -v systemctl >/dev/null || fail "systemctl not found (systemd is required)"

# ---- script and Python environment
echo "Setting up Python environment..."
python3 -m venv "$venv"
"$venv/bin/pip" install --quiet --upgrade pip icalendar recurring-ical-events

mkdir -p ~/.local/bin "$(dirname "$config")" "$units"
sed "1s|.*|#!$venv/bin/python|" "$here/calsync" > ~/.local/bin/calsync
chmod 755 ~/.local/bin/calsync

# ---- config (first install only)
new_config=0
if [ ! -e "$config" ]; then
    install -m 600 "$here/config.example.toml" "$config"
    new_config=1
    echo "Created $config"
else
    echo "Kept your existing $config"
fi

# ---- systemd units
if [ "$sync" = 1 ]; then
    sed "s|@TASK@|$task_bin|" "$here/systemd/calsync.service" > "$units/calsync.service"
else
    grep -v -e '@TASK@' -e '^# SYNC:' -e '^# install.sh --no-sync' \
        "$here/systemd/calsync.service" > "$units/calsync.service"
fi
install -m 644 "$here/systemd/calsync.timer" "$units/calsync.timer"
chmod 644 "$units/calsync.service"
systemctl --user daemon-reload

# ---- Taskwarrior settings
echo "Adding Taskwarrior settings..."
tc() { task rc.confirmation=off rc.verbose=nothing config "$@"; }
tc uda.calkey.type string
tc uda.calkey.label "Cal key"
tc urgency.user.tag.meeting.coefficient 100
tc color.tag.meeting color117

# ---- timer: only start it once there is a real config
echo
if [ "$new_config" = 1 ]; then
    echo "Installed. Next:"
    echo "  1. Edit $config (ICS links and your emails)"
    echo "  2. calsync --emails      # check which addresses your feeds use"
    echo "  3. calsync --dry-run -v  # preview today's meetings"
    echo "  4. systemctl --user enable --now calsync.timer"
else
    systemctl --user enable --now calsync.timer
    echo "Upgraded. Timer is enabled; next run:"
    systemctl --user list-timers calsync.timer --no-pager | sed -n 2p
fi
[ "$sync" = 1 ] && echo "Each run also syncs Taskwarrior ($task_bin sync)." \
                || echo "Sync step left out (--no-sync)."
