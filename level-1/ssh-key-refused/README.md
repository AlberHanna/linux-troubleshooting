# SSH key refused

**You see:** `Permission denied (publickey).` The password works but the key does not, or the key worked yesterday.

**Script:** [`ssh-key-refused.sh`](ssh-key-refused.sh)

```bash
bash ssh-key-refused.sh                                  # check ~/.ssh
bash ssh-key-refused.sh ~/.ssh/id_ed25519                # check one key pair
bash ssh-key-refused.sh ~/.ssh/id_ed25519 user@server    # print the debug command
```

## Why it happens

The server never sees your key, or sees it and rejects it. In order of how often it is the answer:

1. **The wrong key is on the server.** You sent `id_rsa.pub` but the client offers `id_ed25519`. The fingerprints do not match and nobody notices.
2. **Permissions are too open.** `sshd` refuses a key when `~/.ssh` is `777`, the private key is not `600`, or the home folder is group or world writable. This is `StrictModes` doing its job.
3. **The server does not allow key login for that user.** `PubkeyAuthentication no`, an `AllowUsers` line that excludes you, or root login disabled (which is the default, and correct).
4. **Too many keys.** The client offers keys one at a time and the server gives up after `MaxAuthTries` (6 by default). The right key is number seven and never gets tried.
5. **SELinux.** The key files have the wrong label, so `sshd` cannot read them even though the mode looks right.
6. **The wrong user or port.** `ssh admin@host` when the account is `ubuntu@host`, or a non-standard port that a config file overrides.

## What it prints

1. Client and key tool versions.
2. Modes and ownership of `~/.ssh`, the home folder, and every file in `.ssh`.
3. For the key you name: its mode, its fingerprint, and whether the `.pub` file actually matches the private key.
4. The `sshd` settings that matter, if they can be read (`PubkeyAuthentication`, `StrictModes`, `AllowUsers`, `PermitRootLogin`, `AuthorizedKeysFile`, `MaxAuthTries`).
5. SELinux state and the label on `.ssh`.
6. A verdict, then the exact `ssh -vvv` command and the lines to look for in its output.

## What it does not do

It does not connect anywhere, copy keys, or change permissions. It also cannot check the server's side unless you run it on the server: the server's `authorized_keys` and `sshd_config` are on the server.

## The fix, in short

Run `ssh -vvv user@server` and read where it stops. "Offering public key" then "Permission denied" means the server did not accept it: check the key is in `authorized_keys` and the permissions are right on both sides. "Server accepts key" then a signing error means the client side is the problem. Then `ssh-copy-id -i ~/.ssh/id_ed25519.pub user@server` and `ssh -i ~/.ssh/id_ed25519 -o IdentitiesOnly=yes user@server`.
