#!/usr/bin/env bash
# service-wont-start.sh - find out why a systemd service will not start
#
# READ-ONLY. Nothing is started, stopped, restarted or edited.
# It collects the facts systemd already knows, explains the exit code in
# plain words, and prints the commands you can run to fix it.
#
# Usage:
#   bash service-wont-start.sh nginx
#   bash service-wont-start.sh --user gpg-agent     # a user service
#   bash service-wont-start.sh --list               # list failed services
#
# Needs: systemctl (systemd systems only).

set -uo pipefail

SCOPE=""
UNIT=""

usage() {
  sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

have()    { command -v "$1" >/dev/null 2>&1; }
section() { printf '\n--- %s ---\n' "$1"; }
info()    { printf '  %s\n' "$1"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --user) SCOPE="--user" ;;
    --list) UNIT="__LIST__" ;;
    -h|--help) usage ;;
    -*) printf 'unknown option: %s\n' "$1" >&2; usage ;;
    *) UNIT="$1" ;;
  esac
  shift
done

if ! have systemctl; then
  printf 'error: this system does not use systemd (no systemctl found).\n' >&2
  printf 'For SysV init use: service <name> status   and   tail /var/log/messages\n' >&2
  exit 2
fi

if [ "$UNIT" = "__LIST__" ]; then
  section "Services that are in the failed state"
  systemctl $SCOPE list-units --state=failed --no-pager 2>/dev/null
  printf '\n  Run this script with one of those names to see why it failed.\n'
  exit 0
fi

if [ -z "$UNIT" ]; then
  printf 'error: give a service name, for example: bash service-wont-start.sh nginx\n' >&2
  exit 2
fi

printf 'Service check for: %s\n' "$UNIT"
printf 'Scope: %s\n' "${SCOPE:-system}"
printf 'Host: %s\n' "$(hostname 2>/dev/null || echo unknown)"
printf 'This is a read-only check. Nothing will be started or changed.\n'

# ---------------------------------------------------------------- 1. state
section "1. What systemd thinks of it"
printf '  is-active:  %s\n' "$(systemctl $SCOPE is-active "$UNIT" 2>&1 | head -n 1)"
printf '  is-enabled: %s\n' "$(systemctl $SCOPE is-enabled "$UNIT" 2>&1 | head -n 1)"
printf '  is-failed:  %s\n' "$(systemctl $SCOPE is-failed "$UNIT" 2>&1 | head -n 1)"

systemctl $SCOPE status "$UNIT" --no-pager -l 2>&1 | head -n 15 | sed 's/^/  /'

# ---------------------------------------------------------------- 2. properties
section "2. The exit code and how many times it tried"
RESULT="$(systemctl $SCOPE show -p Result --value "$UNIT" 2>/dev/null)"
MAINSTATUS="$(systemctl $SCOPE show -p ExecMainStatus --value "$UNIT" 2>/dev/null)"
MAINCODE="$(systemctl $SCOPE show -p ExecMainCode --value "$UNIT" 2>/dev/null)"
NRESTARTS="$(systemctl $SCOPE show -p NRestarts --value "$UNIT" 2>/dev/null)"
info "Result: $RESULT"
info "ExecMainCode: $MAINCODE   ExecMainStatus: $MAINSTATUS   Restarts: $NRESTARTS"

case "$MAINSTATUS" in
  203) info "203/EXEC means systemd could not run the program at all:"
       info "wrong path, missing file, no execute permission, or a bad #! line." ;;
  217) info "217/USER means the user named in the unit does not exist on this machine." ;;
  200) info "200/CHDIR means the WorkingDirectory in the unit does not exist." ;;
  233) info "233/NOTUNIX means the file it tried to run is not a program systemd can run." ;;
  226) info "226/NAMESPACE means systemd could not set up the sandbox in the unit." ;;
  1)   info "1/FAILURE means the program started and then failed on its own." ;;
  0)   info "0 means the last run exited cleanly; the problem may be earlier." ;;
  "")  info "systemd reported no exit status at all, so it is probably not"
       info "answering here. Run this script on the server itself." ;;
  *)   info "Unusual code. The log in section 4 will say more than the number." ;;
esac

# ---------------------------------------------------------------- 3. the unit
section "3. The unit file systemd is actually using"
systemctl $SCOPE cat "$UNIT" 2>&1 | grep -E '^\s*(#|\[|ExecStart|ExecStartPre|WorkingDirectory|User|Group|Environment|Type|Restart)' | head -n 25 | sed 's/^/  /'

EXEC_PATH="$(systemctl $SCOPE show -p ExecStart --value "$UNIT" 2>/dev/null |
  sed -n 's/.*path=\([^ ;]*\).*/\1/p' | head -n 1)"
WORKDIR="$(systemctl $SCOPE show -p WorkingDirectory --value "$UNIT" 2>/dev/null)"
RUNAS="$(systemctl $SCOPE show -p User --value "$UNIT" 2>/dev/null)"

printf '\n'
if [ -n "$EXEC_PATH" ]; then
  info "Program: $EXEC_PATH"
  if [ ! -e "$EXEC_PATH" ]; then
    info "PROBLEM: that file does not exist."
  elif [ ! -x "$EXEC_PATH" ]; then
    info "PROBLEM: that file exists but is not executable (chmod +x is needed)."
  else
    info "The file exists and is executable. Good."
  fi
else
  info "systemd did not report an ExecStart path. Check the unit file above."
fi

if [ -n "$WORKDIR" ] && [ "$WORKDIR" != "-" ]; then
  info "WorkingDirectory: $WORKDIR"
  [ -d "$WORKDIR" ] || info "PROBLEM: that directory does not exist."
fi

if [ -n "$RUNAS" ]; then
  info "Runs as user: $RUNAS"
  id -u "$RUNAS" >/dev/null 2>&1 || info "PROBLEM: that user does not exist on this machine."
fi

# ---------------------------------------------------------------- 4. journal
section "4. The last 40 log lines for this service"
if have journalctl; then
  journalctl $SCOPE -u "$UNIT" -n 40 --no-pager 2>&1 | sed 's/^/  /'
else
  info "journalctl is not available."
fi

# ---------------------------------------------------------------- verdict
section "VERDICT"
case "$MAINSTATUS" in
  203|200|217|233)
    printf '  The service never got going. The program, its directory or its\n'
    printf '  user is missing or not executable. Fix that, then try again.\n' ;;
  1)
    printf '  The program started and then failed. The reason is in the log\n'
    printf '  lines in section 4 - read the last few lines first.\n' ;;
  *)
    printf '  Read section 2 for the exit code meaning and section 4 for the\n'
    printf '  program output. The last lines of the log usually name the cause.\n' ;;
esac

cat <<'NEXT'

WHAT TO DO NEXT
Nothing below is run for you. Try them in this order.

  1. Read the full log with the explanation lines kept:
       journalctl -xeu <name> --no-pager

  2. If you edited the unit file, systemd is still using the old copy:
       sudo systemctl daemon-reload
       sudo systemctl restart <name>

  3. Test the program's own config before blaming systemd:
       sudo nginx -t              # nginx
       sudo sshd -t               # ssh
       sudo apachectl configtest  # apache

  4. 203/EXEC: check the path and the first line of the script:
       ls -l /path/from/the/unit
       head -n 1 /path/from/the/unit

  5. 200/CHDIR: create the WorkingDirectory, or remove that line from the unit.

  6. 217/USER: create the user the unit asks for, or change the User= line.

  7. Port already in use (the log says "Address already in use")? That is a
     different problem - see the port-in-use folder in this repo.

A service that keeps restarting is not fixed by restarting it faster.
Fix the cause, then start it once.
NEXT
