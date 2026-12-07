#!/usr/bin/env bash
# ssh-key-refused.sh - why SSH says "Permission denied (publickey)"
#
# READ-ONLY. Nothing is changed and no connection is opened.
# It checks the things that cause this message most often: file permissions
# on the client, the key pair itself, and the server settings that can be
# read from this machine.
#
# Usage:
#   bash ssh-key-refused.sh                                  check ~/.ssh
#   bash ssh-key-refused.sh ~/.ssh/id_ed25519                check one key
#   bash ssh-key-refused.sh ~/.ssh/id_ed25519 user@server    also print the
#                                                            exact debug command
#
# Needs: ssh-keygen. sshd settings are only checked when they are readable,
# which usually means running as root on the server itself.

set -uo pipefail

KEY="${1:-}"
TARGET="${2:-}"

have()    { command -v "$1" >/dev/null 2>&1; }
section() { printf '\n--- %s ---\n' "$1"; }
info()    { printf '  %s\n' "$1"; }
warn()    { printf '  PROBLEM: %s\n' "$1"; }
ok()      { printf '  OK: %s\n' "$1"; }

case "${1:-}" in -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac

SSH_DIR="$HOME/.ssh"

printf 'SSH key check\n'
printf 'User: %s   Home: %s\n' "$(id -un 2>/dev/null || echo unknown)" "$HOME"
printf 'This is a read-only check. Nothing will be changed.\n'

# ---------------------------------------------------------------- 1. versions
section "1. Environment"
if have ssh; then info "Client: $(ssh -V 2>&1 | head -n 1)"; else warn "ssh client not found"; fi
if have ssh-keygen; then info "ssh-keygen: $(command -v ssh-keygen)"; else
  warn "ssh-keygen not found - cannot inspect keys"
fi

# ---------------------------------------------------------------- 2. dirs
section "2. Permissions on the .ssh folder and the home folder"
if [ ! -d "$SSH_DIR" ]; then
  warn "$SSH_DIR does not exist. There is no key here yet."
  info "Create one with: ssh-keygen -t ed25519 -C \"you@machine\""
else
  stat -c '  %A  %U:%G  %n' "$SSH_DIR"
  MODE="$(stat -c '%a' "$SSH_DIR")"
  if [ "$MODE" = "700" ] || [ "$MODE" = "750" ] || [ "$MODE" = "755" ]; then
    ok ".ssh is $MODE"
  else
    warn ".ssh is $MODE. It should be 700. Fix: chmod 700 ~/.ssh"
  fi

  stat -c '  %A  %U:%G  %n' "$HOME"
  HMODE="$(stat -c '%a' "$HOME")"
  # world/group writable home directory is refused by StrictModes
  case "$HMODE" in
    *[2367]) warn "Your home folder is group or world writable ($HMODE). sshd with StrictModes yes refuses that."
             info "Fix: chmod g-w,o-w $HOME" ;;
    *) ok "Home folder mode is $HMODE (not group or world writable)" ;;
  esac

  printf '\n  Files in %s:\n' "$SSH_DIR"
  ls -la "$SSH_DIR" 2>/dev/null | sed 's/^/    /'
fi

# ---------------------------------------------------------------- 3. key pair
section "3. The key pair"
if [ -z "$KEY" ]; then
  info "No key given. Files that look like private keys:"
  for f in "$SSH_DIR"/id_*; do
    case "$f" in
      *.pub|*'*') continue ;;
    esac
    [ -f "$f" ] && printf '    %s\n' "$f"
  done
  info "Run again with one of them: bash ssh-key-refused.sh $SSH_DIR/id_ed25519"
else
  if [ ! -f "$KEY" ]; then
    warn "$KEY does not exist"
  else
    stat -c '  %A  %U:%G  %n' "$KEY"
    KMODE="$(stat -c '%a' "$KEY")"
    case "$KMODE" in
      600|400) ok "private key mode is $KMODE" ;;
      *) warn "private key mode is $KMODE. It must be 600. Fix: chmod 600 $KEY" ;;
    esac

    if [ -f "$KEY.pub" ]; then
      stat -c '  %A  %U:%G  %n' "$KEY.pub"
      if have ssh-keygen; then
        printf '  Fingerprint: '
        ssh-keygen -lf "$KEY.pub" 2>/dev/null || info "could not read $KEY.pub"
        printf '  Type: %s   Comment: %s\n' \
          "$(cut -d' ' -f1 "$KEY.pub" 2>/dev/null)" \
          "$(cut -d' ' -f3- "$KEY.pub" 2>/dev/null)"
      fi
      if have ssh-keygen; then
        DERIVED="$(ssh-keygen -y -f "$KEY" 2>/dev/null)"
        if [ -z "$DERIVED" ]; then
          warn "ssh-keygen could not read the private key. It may be encrypted"
          info "(that is fine, you will be asked for the passphrase) or damaged."
        else
          PUBTEXT="$(cut -d' ' -f1,2 "$KEY.pub" 2>/dev/null)"
          DERIVED_KEY="$(printf '%s' "$DERIVED" | cut -d' ' -f1,2)"
          if [ "$DERIVED_KEY" = "$PUBTEXT" ]; then
            ok "the .pub file matches the private key"
          else
            warn "the .pub file does NOT match the private key."
            info "The public key you gave the server is not the one this key signs with."
            info "Re-copy the right one: ssh-copy-id -i $KEY.pub user@server"
          fi
        fi
      fi
    else
      info "$KEY.pub is missing. ssh-copy-id and most servers want it."
      info "Rebuild it with: ssh-keygen -y -f $KEY > $KEY.pub"
    fi
  fi
fi

# ---------------------------------------------------------------- 4. server
section "4. Server settings (only if this machine is the SSH server)"
if [ -r /etc/ssh/sshd_config ] || have sshd; then
  if [ "$(id -u)" = "0" ] && have sshd; then
    EFFECTIVE="$(sshd -T 2>/dev/null)"
  else
    EFFECTIVE="$(grep -vE '^\s*(#|$)' /etc/ssh/sshd_config 2>/dev/null)"
  fi
  if [ -n "$EFFECTIVE" ]; then
    printf '%s\n' "$EFFECTIVE" |
      grep -iE '^(pubkeyauthentication|passwordauthentication|permitrootlogin|authorizedkeysfile|strictmodes|allowusers|allowgroups|denyusers|denygroups|maxauthtries|port) ' |
      sed 's/^/  /'
    case "$EFFECTIVE" in
      *"pubkeyauthentication no"*) warn "PubkeyAuthentication is off. Keys cannot work." ;;
    esac
    case "$EFFECTIVE" in
      *"strictmodes no"*) info "StrictModes is off, so file permissions are not the reason here." ;;
    esac
  else
    info "Could not read the sshd config (needs root). Skipped."
  fi
  if [ -f "$SSH_DIR/authorized_keys" ]; then
    stat -c '  %A  %U:%G  %n' "$SSH_DIR/authorized_keys"
    info "Keys in authorized_keys: $(grep -cE '^(ssh-|ecdsa-|sk-)' "$SSH_DIR/authorized_keys" 2>/dev/null)"
  fi
else
  info "No sshd config readable here. Run this script on the server to check its side."
fi

# ---------------------------------------------------------------- 5. selinux
section "5. SELinux (only if it is on)"
if have getenforce; then
  MODE="$(getenforce 2>/dev/null)"
  info "SELinux: $MODE"
  if [ "$MODE" = "Enforcing" ] && [ -d "$SSH_DIR" ]; then
    ls -Zd "$SSH_DIR" 2>/dev/null | sed 's/^/  /'
    info "Wrong context on .ssh stops key login. Fix: restorecon -Rv ~/.ssh"
  fi
else
  info "SELinux is not installed or not enabled. Nothing to check."
fi

# ---------------------------------------------------------------- verdict
section "VERDICT"
printf '  "Permission denied (publickey)" means the server did not accept any key\n'
printf '  you offered. It is one of these, in this order of likelihood:\n'
printf '    1. the key on the server is not the key you are sending\n'
printf '    2. file permissions on either side are too open\n'
printf '    3. the server does not allow key login for that user\n'
printf '    4. you are sending the wrong key, or too many keys\n'

cat <<'NEXT'

WHAT TO DO NEXT
Nothing below is run for you.

  1. See exactly what happens, key by key:
       ssh -vvv user@server
     In the output, look for these lines in order:
       "Offering public key: ..."        what you sent
       "Server accepts key: ..."         the server said yes, then signing failed
       "Authentications that can continue: publickey"
       "Permission denied (publickey)."  nothing was accepted

  2. Send the right key, and make the client use only that key:
       ssh-copy-id -i ~/.ssh/id_ed25519.pub user@server
       ssh -i ~/.ssh/id_ed25519 -o IdentitiesOnly=yes user@server

  3. Fix permissions on the client:
       chmod 700 ~/.ssh
       chmod 600 ~/.ssh/id_ed25519
       chmod 644 ~/.ssh/id_ed25519.pub

  4. Fix permissions on the server (as that user, on the server):
       chmod 700 ~/.ssh
       chmod 600 ~/.ssh/authorized_keys
       chmod g-w,o-w ~
       restorecon -Rv ~/.ssh        # only if SELinux is Enforcing

  5. Check the server allows this user:
       sudo sshd -T | grep -Ei 'allowusers|allowgroups|pubkey|permitroot'

  6. Too many keys is a real cause: the server allows 6 tries by default
     (MaxAuthTries). If you have many keys, use -o IdentitiesOnly=yes.

  7. Root login is off by default on most servers. Log in as your normal
     user first, then use sudo.
NEXT
