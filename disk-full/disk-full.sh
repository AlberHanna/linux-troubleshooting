#!/usr/bin/env bash
# disk-full.sh - find out what is filling a disk on Linux
#
# READ-ONLY. This script does not delete, move or change anything.
# It looks, explains what it found in plain words, and prints the exact
# commands you can run yourself to free space.
#
# Usage:
#   bash disk-full.sh                 check / (the root filesystem)
#   bash disk-full.sh /var            check a specific path
#   bash disk-full.sh /var 20         also list the 20 largest files
#
# Needs: df, du, find (standard). lsof, journalctl and docker are used
# only if they exist on the machine.
#
# Exit code: 0 if a filesystem is full or nearly full, 1 if all look fine,
#            2 on bad usage.

set -uo pipefail

TARGET="${1:-/}"
TOPN="${2:-10}"

have()    { command -v "$1" >/dev/null 2>&1; }
section() { printf '\n--- %s ---\n' "$1"; }
info()    { printf '  %s\n' "$1"; }

case "$1" in -h|--help) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
case "$TOPN" in ''|*[!0-9]*) TOPN=10 ;; esac

if [ ! -d "$TARGET" ]; then
  printf 'error: %s is not a directory\n' "$TARGET" >&2
  exit 2
fi

printf 'Disk check for: %s\n' "$TARGET"
printf 'Host: %s\n' "$(hostname 2>/dev/null || echo unknown)"
printf 'Date: %s\n' "$(date)"
printf 'This is a read-only check. Nothing will be deleted or changed.\n'

# ---------------------------------------------------------------- 1. usage
section "1. How full each filesystem is"
df -h -x tmpfs -x devtmpfs 2>/dev/null || df -h

FS="$(df -P "$TARGET" 2>/dev/null | awk 'NR==2 {print $6}')"
USE="$(df -P "$TARGET" 2>/dev/null | awk 'NR==2 {print $5}')"
AVAIL="$(df -P "$TARGET" 2>/dev/null | awk 'NR==2 {print $4}')"
USE="${USE%\%}"
case "$USE" in ''|*[!0-9]*) USE=0 ;; esac

printf '\n  The filesystem holding %s is %s\n' "$TARGET" "${FS:-unknown}"
printf '  It is %s%% full, with %s KB free.\n' "$USE" "${AVAIL:-unknown}"

# ---------------------------------------------------------------- 2. inodes
section "2. Inodes (running out of file slots, not space)"
if df -i "$TARGET" >/dev/null 2>&1; then
  df -i "$TARGET" | awk 'NR==1 || NR==2'
  IUSE="$(df -i "$TARGET" 2>/dev/null | awk 'NR==2 {print $5}')"
  IUSE="${IUSE%\%}"
  case "$IUSE" in ''|*[!0-9]*) IUSE=0 ;; esac
  if [ "$IUSE" -ge 95 ]; then
    printf '\n  WARNING: inodes are %s%% used. Space is fine, but no new files\n' "$IUSE"
    printf '  can be created. Millions of tiny files are the usual cause.\n'
  fi
else
  info "df -i is not available on this system."
fi

# ---------------------------------------------------------------- 3. folders
section "3. The biggest folders under $TARGET"
if have du; then
  du -xh --max-depth=1 "$TARGET" 2>/dev/null | sort -h | tail -n 15 |
    awk -F'\t' '{printf "  %8s  %s\n", $1, $2}'
  printf '  (only this filesystem is counted; other mounts are skipped)\n'
else
  info "du is not installed."
fi

# ---------------------------------------------------------------- 4. files
section "4. The largest files over 200 MB (top $TOPN)"
if have find; then
  find "$TARGET" -xdev -type f -size +200M -printf '%s\t%p\n' 2>/dev/null |
    sort -rn | head -n "$TOPN" |
    awk -F'\t' '{printf "  %8.1f MB  %s\n", $1/1048576, $2}'
else
  info "find is not installed."
fi

# ---------------------------------------------------------------- 5. deleted
section "5. Files deleted but still held open"
info "A deleted file keeps its space until the program holding it lets go."
if have lsof; then
  lsof +L1 2>/dev/null | head -n 20
  printf '  (if nothing is listed above, this is not the problem)\n'
else
  info "lsof is not installed, so this check was skipped."
  info "You can install it with: sudo apt install lsof   (or: sudo dnf install lsof)"
fi

# ---------------------------------------------------------------- 6. logs
section "6. System logs"
if have journalctl; then
  journalctl --disk-usage 2>/dev/null || info "journalctl could not read the journal (try with sudo)."
else
  info "No journalctl on this system."
fi

# ---------------------------------------------------------------- 7. docker
if have docker; then
  section "7. Docker disk usage"
  docker system df 2>/dev/null || info "docker is installed but could not be reached (try with sudo)."
fi

# ---------------------------------------------------------------- verdict
section "VERDICT"
if [ "$USE" -ge 95 ]; then
  printf '  %s is %s%% full. This is the problem.\n' "${FS:-The filesystem}" "$USE"
  STATUS=0
elif [ "$USE" -ge 85 ]; then
  printf '  %s is %s%% full. Not full yet, but it is getting close.\n' "${FS:-The filesystem}" "$USE"
  STATUS=0
else
  printf '  %s is %s%% full. Space is not the problem on this filesystem.\n' "${FS:-The filesystem}" "$USE"
  printf '  If a program still says "No space left on device", look at the\n'
  printf '  inode count in section 2, or check another filesystem with: df -h\n'
  STATUS=1
fi

cat <<'NEXT'

WHAT TO DO NEXT
These are the safe ways to free space, from least risky to most. Run one at
a time and check "df -h" after each. Nothing here is run for you.

  1. Old system logs (usually safe):
       sudo journalctl --vacuum-size=200M

  2. Package manager cache (safe, it is only downloads):
       sudo apt clean            # Debian, Ubuntu
       sudo dnf clean all        # Fedora, RHEL, Rocky

  3. Docker leftovers (safe if no container needs them):
       docker system df
       docker image prune -a     # unused images
       docker builder prune      # build cache

  4. A big folder you found in section 3 - look inside it first:
       sudo du -xh --max-depth=1 /var | sort -h | tail

  5. A deleted file still held open (section 5): find the program in the
     PID column and restart that program. The space comes back by itself.

  6. Old kernels (Ubuntu, keep the running one):
       sudo apt autoremove --purge

Be careful with rm. "rm -rf" on the wrong path cannot be undone, and a
folder that looks unused can be the one thing the machine needs.
NEXT

exit "$STATUS"
