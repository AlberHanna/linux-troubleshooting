#!/usr/bin/env bash
# port-in-use.sh - find out which program is holding a TCP port
#
# READ-ONLY. Nothing is stopped and no process is killed.
# It shows who owns the port, explains what that means, and prints the
# safe ways to free it.
#
# Usage:
#   bash port-in-use.sh 8080      who is using port 8080
#   bash port-in-use.sh           list every listening TCP port
#
# Needs: ss (iproute2) or lsof. Both are used when present.
# The process name and PID are only visible for other users' processes
# when you run this as root.

set -uo pipefail

PORT="${1:-}"

have()    { command -v "$1" >/dev/null 2>&1; }
section() { printf '\n--- %s ---\n' "$1"; }
info()    { printf '  %s\n' "$1"; }

case "$PORT" in -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac

if ! have ss && ! have lsof; then
  printf 'error: neither ss nor lsof is installed.\n' >&2
  printf 'Install one: sudo apt install iproute2 lsof   (or: sudo dnf install iproute lsof)\n' >&2
  exit 2
fi

# ---------------------------------------------------------------- all ports
if [ -z "$PORT" ]; then
  printf 'Listening TCP ports on: %s\n' "$(hostname 2>/dev/null || echo unknown)"
  printf 'Read-only check. Nothing will be stopped.\n'
  section "Every listening TCP socket"
  if have ss; then
    ss -tlnp 2>/dev/null | sed 's/^/  /'
  else
    lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | sed 's/^/  /'
  fi
  cat <<'NEXT'

HOW TO READ THIS
  Local Address:Port   the address the program listens on
  0.0.0.0:8080         every network interface, all addresses
  127.0.0.1:8080       this machine only, nothing from outside
  [::]:8080            the same, on IPv6
  *:8080               both

  A port taken on 0.0.0.0 or * conflicts with everything on that port.
  A port taken on 127.0.0.1 only conflicts with other local programs.

  To look at one port:  bash port-in-use.sh 8080
NEXT
  exit 0
fi

case "$PORT" in
  ''|*[!0-9]*)
    printf 'error: "%s" is not a port number (use 1-65535)\n' "$PORT" >&2
    exit 2 ;;
esac

printf 'Port check for: %s\n' "$PORT"
printf 'Host: %s\n' "$(hostname 2>/dev/null || echo unknown)"
printf 'This is a read-only check. Nothing will be stopped or killed.\n'

# ---------------------------------------------------------------- listeners
section "1. Who is listening on port $PORT (TCP)"
FOUND=0
if have ss; then
  OUT="$(ss -tlnp "sport = :$PORT" 2>/dev/null | tail -n +2)"
  if [ -n "$OUT" ]; then
    printf '%s\n' "$OUT" | sed 's/^/  /'
    FOUND=1
  fi
fi
if [ "$FOUND" -eq 0 ] && have lsof; then
  OUT="$(lsof -nP -iTCP:"$PORT" -sTCP:LISTEN 2>/dev/null)"
  if [ -n "$OUT" ]; then
    printf '%s\n' "$OUT" | sed 's/^/  /'
    FOUND=1
  fi
fi
[ "$FOUND" -eq 1 ] || info "Nothing is listening on TCP port $PORT right now."

section "2. The same port over UDP"
if have ss; then
  ss -ulnp "sport = :$PORT" 2>/dev/null | tail -n +2 | sed 's/^/  /'
else
  info "ss is not installed, UDP check skipped."
fi

# ---------------------------------------------------------------- process
section "3. The program behind it"
PIDS=""
if have ss; then
  PIDS="$(ss -tlnp "sport = :$PORT" 2>/dev/null |
    grep -o 'pid=[0-9]*' | cut -d= -f2 | sort -u | tr '\n' ' ')"
fi
if [ -z "$PIDS" ] && have lsof; then
  PIDS="$(lsof -nP -iTCP:"$PORT" -sTCP:LISTEN -t 2>/dev/null | sort -u | tr '\n' ' ')"
fi

if [ -n "$PIDS" ]; then
  for pid in $PIDS; do
    printf '  Process %s:\n' "$pid"
    ps -o pid=,ppid=,user=,etime=,args= -p "$pid" 2>/dev/null | sed 's/^/    /'
    if have systemctl; then
      UNITLINE="$(systemctl status "$pid" --no-pager 2>/dev/null | head -n 1)"
      case "$UNITLINE" in
        *"$pid"*) info "    This process belongs to: $(printf '%s' "$UNITLINE" | awk '{print $2}')" ;;
        *) info "    Not started by systemd (or systemd cannot see it)." ;;
      esac
    fi
  done
elif [ "$FOUND" -eq 1 ]; then
  info "No PID could be read. Run the script as root to see other users' processes:"
  info "  sudo bash port-in-use.sh $PORT"
else
  info "No process: nothing is listening on this port, so nothing is holding it."
fi

# ---------------------------------------------------------------- verdict
section "VERDICT"
if [ "$FOUND" -eq 1 ]; then
  printf '  Port %s is taken. That is why your program says "Address already in use".\n' "$PORT"
  printf '  The owner is shown in section 1 and its details in section 3.\n'
  STATUS=0
else
  printf '  Port %s looks free for TCP.\n' "$PORT"
  printf '  If your program still fails, check that it is binding the same\n'
  printf '  address you checked, and check IPv6: a program on [::]:%s also\n' "$PORT"
  printf '  blocks 0.0.0.0:%s on many systems.\n' "$PORT"
  STATUS=1
fi

cat <<'NEXT'

WHAT TO DO NEXT
Nothing below is run for you. Pick the one that fits the situation.

  1. The port belongs to a service you do not need right now:
       sudo systemctl stop <service>
     Stop it properly. Do not kill it: systemd will just start it again.

  2. You need both programs to keep running: give yours another port.
     Change the port in the program's own config file, not in a firewall.

  3. The port is only bound to 127.0.0.1 and you need it from outside:
     that is not a conflict, it is the bind address. Change it to 0.0.0.0.

  4. You really do need to stop a process that systemd does not manage:
       kill <pid>              # asks it to stop, it can clean up
       kill -9 <pid>           # last resort, no cleanup, can corrupt data
     Always try the first one and give it a few seconds.

  5. To watch a port over time (who takes it at boot):
       sudo ss -tlnp | grep :8080

Never kill a process you cannot identify. On a production server an unknown
process on a port is worth understanding before it is worth killing.
NEXT

exit "$STATUS"
