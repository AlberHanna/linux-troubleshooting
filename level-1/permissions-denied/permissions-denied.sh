#!/usr/bin/env bash
# permissions-denied.sh - read a "Permission denied" error properly
#
# READ-ONLY. Nothing is changed. It shows the mode of the file and of every
# folder above it, says in plain words who may do what, finds the exact
# component that blocks you, and prints the narrowest correct fix.
#
# Usage:
#   bash permissions-denied.sh /var/log/app.log
#   bash permissions-denied.sh /var/log/app.log alice   # as if you were alice
#   bash permissions-denied.sh /srv/app                 # check a folder
#
# Needs: stat, id. namei, getfacl, lsattr and getenforce are used if present.
# Run as root to see the real answer for files you cannot read yourself.

set -uo pipefail

RAW="${1:-}"
WHO="${2:-}"

have()    { command -v "$1" >/dev/null 2>&1; }
section() { printf '\n--- %s ---\n' "$1"; }
info()    { printf '  %s\n' "$1"; }
warn()    { printf '  PROBLEM: %s\n' "$1"; }

case "$RAW" in
  -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
if [ -z "$RAW" ]; then
  sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
fi

# absolute path
case "$RAW" in
  /*) PATH_CHECK="$RAW" ;;
  *)  PATH_CHECK="$PWD/$RAW" ;;
esac
# strip a trailing slash (but keep / itself)
if [ "$PATH_CHECK" != "/" ]; then PATH_CHECK="${PATH_CHECK%/}"; fi

if [ ! -e "$PATH_CHECK" ]; then
  printf 'error: %s does not exist (or a folder above it is not reachable)\n' "$PATH_CHECK" >&2
  printf 'If the file exists, a parent folder is blocking you. Check with:\n' >&2
  printf '  namei -l %s\n' "$PATH_CHECK" >&2
  exit 2
fi

# ---------------------------------------------------------------- who
if [ -n "$WHO" ]; then
  if ! UID_="$(id -u "$WHO" 2>/dev/null)"; then
    printf 'error: no such user: %s\n' "$WHO" >&2
    exit 2
  fi
  GID_="$(id -g "$WHO")"
  GROUPS_="$(id -G "$WHO")"
  WHO_LABEL="$WHO"
else
  UID_="$(id -u)"
  GID_="$(id -g)"
  GROUPS_="$(id -G)"
  WHO_LABEL="$(id -un) (you)"
fi

printf 'Permission check for: %s\n' "$PATH_CHECK"
printf 'Asking for the point of view of: %s\n' "$WHO_LABEL"
printf 'Groups: %s\n' "$GROUPS_"
printf 'This is a read-only check. Nothing will be changed.\n'

# ---------------------------------------------------------------- helpers
bits_for() {  # $1 = mode string from stat %A, $2 = owner|group|other
  case "$2" in
    owner) printf '%s' "${1:1:3}" ;;
    group) printf '%s' "${1:4:3}" ;;
    *)     printf '%s' "${1:7:3}" ;;
  esac
}

class_for() {  # $1 = path -> owner|group|other for this user
  local fu fg g
  fu="$(stat -Lc '%u' "$1" 2>/dev/null)" || return 1
  fg="$(stat -Lc '%g' "$1" 2>/dev/null)" || return 1
  if [ "$UID_" = "$fu" ]; then printf 'owner'; return 0; fi
  for g in $GROUPS_; do
    if [ "$g" = "$fg" ]; then printf 'group'; return 0; fi
  done
  printf 'other'
}

has_bit() {  # $1 = three chars like rwx, $2 = r|w|x
  # s and t are the execute bit with setuid/setgid/sticky, so they count as x.
  # S and T mean the same flags WITHOUT execute, so they do not.
  case "$2" in
    x) case "$1" in *x*|*s*|*t*) return 0 ;; *) return 1 ;; esac ;;
    *) case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac ;;
  esac
}

# ---------------------------------------------------------------- 1. facts
section "1. The file itself"
stat -Lc '  mode %A (%a)   owner %U   group %G   size %s   %n' "$PATH_CHECK" 2>/dev/null ||
  ls -ld "$PATH_CHECK" | sed 's/^/  /'

if [ -L "$RAW" ]; then
  info "This is a symbolic link. The checks below follow it to the real file."
  info "Link target: $(readlink -f "$RAW" 2>/dev/null)"
fi

# ---------------------------------------------------------------- 2. path
section "2. Every folder above it (each one needs x to be entered)"
if have namei; then
  namei -l "$PATH_CHECK" 2>/dev/null | sed 's/^/  /'
else
  info "namei is not installed, showing plain ls instead:"
  ls -ld "$PATH_CHECK" 2>/dev/null | sed 's/^/  /'
fi

# ---------------------------------------------------------------- 3. reading
section "3. Who may do what, in plain words"
MODE="$(stat -Lc '%A' "$PATH_CHECK" 2>/dev/null)"
TYPE_CH="${MODE:0:1}"
case "$TYPE_CH" in
  d) TYPE_WORD="folder" ;;
  -) TYPE_WORD="file" ;;
  l) TYPE_WORD="symbolic link" ;;
  *) TYPE_WORD="special file" ;;
esac

say_bits() {  # $1 = three chars, $2 = "the owner" | "the group" | "everyone else"
  local b="$1" what="$2" parts=""
  if has_bit "$b" r; then parts="read"; fi
  if has_bit "$b" w; then
    if [ -n "$parts" ]; then parts="$parts, write"; else parts="write"; fi
  fi
  if has_bit "$b" x; then
    if [ -n "$parts" ]; then parts="$parts, enter"; else parts="enter"; fi
  fi
  if [ -z "$parts" ]; then
    printf '  %s: nothing\n' "$what"
  else
    printf '  %s: can %s\n' "$what" "$parts"
  fi
}

printf '  This is a %s.\n' "$TYPE_WORD"
say_bits "$(bits_for "$MODE" owner)" "the owner ($(stat -Lc '%U' "$PATH_CHECK" 2>/dev/null))"
say_bits "$(bits_for "$MODE" group)" "the group ($(stat -Lc '%G' "$PATH_CHECK" 2>/dev/null))"
say_bits "$(bits_for "$MODE" other)" "everyone else"

CLASS="$(class_for "$PATH_CHECK")"
BITS="$(bits_for "$MODE" "$CLASS")"
case "$CLASS" in
  owner) CLASS_WORD="the owner" ;;
  group) CLASS_WORD="a member of the owning group" ;;
  other) CLASS_WORD="everyone else" ;;
esac
printf '\n  %s counts as %s here, so the "%s" part applies.\n' "$WHO_LABEL" "$CLASS_WORD" "$BITS"

# ---------------------------------------------------------------- 4. blocking
section "4. What is actually blocking"
BLOCKER=""
if [ -d "$PATH_CHECK" ]; then
  LAST_DIR="$PATH_CHECK"
else
  LAST_DIR="$(dirname "$PATH_CHECK")"
fi

rest="${LAST_DIR#/}"
cur=""
if [ "$LAST_DIR" = "/" ]; then rest=""; fi

OLD_IFS="$IFS"
IFS=/
for part in $rest; do
  cur="$cur/$part"
  if [ ! -e "$cur" ]; then
    BLOCKER="$cur"
    warn "missing: $cur"
    break
  fi
  c="$(class_for "$cur")"
  m="$(stat -Lc '%A' "$cur" 2>/dev/null)"
  b="$(bits_for "$m" "$c")"
  if ! has_bit "$b" x; then
    BLOCKER="$cur"
    warn "cannot enter $cur  (mode $m, your part is \"$b\", no x)"
    break
  fi
done
IFS="$OLD_IFS"

if [ -z "$BLOCKER" ]; then
  if [ -d "$PATH_CHECK" ]; then
    if ! has_bit "$BITS" x; then
      BLOCKER="$PATH_CHECK"
      warn "you cannot enter $PATH_CHECK (your part is \"$BITS\", no x)"
    elif ! has_bit "$BITS" r; then
      info "You can enter $PATH_CHECK but not list it (your part is \"$BITS\")."
      info "That is normal for a shared folder: names work if you know them."
    else
      info "You can enter and list $PATH_CHECK."
    fi
  else
    if has_bit "$BITS" r; then
      info "You may read $PATH_CHECK. Every folder above it lets you in."
      info "If a program still says \"Permission denied\", it probably runs as"
      info "another user. Check: ps -o user= -p <pid>"
    else
      BLOCKER="$PATH_CHECK"
      warn "you may not read $PATH_CHECK (your part is \"$BITS\", no r)"
    fi
  fi
fi

# ---------------------------------------------------------------- 5. extras
section "5. The other two things that can say no"
if have getfacl; then
  ACL="$(getfacl -p "$PATH_CHECK" 2>/dev/null | grep -vE '^#')"
  if printf '%s\n' "$ACL" | grep -qE '^user:[^:]+:|^mask:'; then
    info "An ACL is set on this path. It can grant or limit access on its own:"
    printf '%s\n' "$ACL" | sed 's/^/    /'
  else
    info "No ACL beyond the normal mode bits."
  fi
else
  info "getfacl is not installed (package acl). ACL check skipped."
fi

if have getenforce; then
  info "SELinux: $(getenforce 2>/dev/null)"
  if [ "$(getenforce 2>/dev/null)" = "Enforcing" ]; then
    ls -Zd "$PATH_CHECK" 2>/dev/null | sed 's/^/    /'
    info "A wrong label also gives \"Permission denied\" even when the mode looks fine."
  fi
else
  info "SELinux not present. Nothing to check there."
fi

if have lsattr; then
  ATTR="$(lsattr -d "$PATH_CHECK" 2>/dev/null | awk '{print $1}')"
  case "$ATTR" in
    *i*) warn "the immutable flag (i) is set. Not even root can write until it is removed." ;;
  esac
fi

# ---------------------------------------------------------------- verdict
section "VERDICT"
if [ -n "$BLOCKER" ]; then
  printf '  The block is at: %s\n' "$BLOCKER"
  printf '  Fix that one component. Do not change every folder above it.\n'
  STATUS=0
else
  printf '  The normal file permissions allow this. Look at section 5, or at\n'
  printf '  the user the program really runs as (for example www-data).\n'
  STATUS=1
fi

cat <<'NEXT'

WHAT TO DO NEXT
Nothing below is run for you. Pick the narrowest fix that solves it.

  A. The right user needs the file: give the file to that user or group.
       sudo chown alice:app /srv/app/config.yml

  B. A group of people needs it: use the group, not the whole world.
       sudo chgrp app /srv/app/config.yml
       sudo chmod 640 /srv/app/config.yml      # owner rw, group r, others none
       sudo usermod -aG app alice              # alice must log out and in again

  C. One extra person needs access, and the group is not right:
       sudo setfacl -m u:alice:r /srv/app/config.yml

  D. A folder needs to be entered but not listed:
       sudo chmod o+x /srv/app                  # enter only, no listing
     or better, give it to the group:  sudo chgrp app /srv/app && sudo chmod 750 /srv/app

  E. A program runs as its own user and cannot read its files:
       sudo chown -R www-data:www-data /var/www/site
     Check who it really runs as first:  ps -o user= -p <pid>

WHY NOT chmod 777
  777 means everyone on the machine can write the file: any other user, any
   broken service, any script that gets exploited. It hides the real problem
   too, so the next person cannot tell who was supposed to own the file. On
   any server you care about, 777 is a finding in an audit. Use A to D.

TO CHECK YOUR WORK
   sudo -u alice test -r /path/to/file && echo "alice can read it"
   namei -l /path/to/file
NEXT

exit "$STATUS"
