# linux-troubleshooting

Short, safe fixes for the Linux problems I hit most as a system administrator. Diagnose first, then fix.

Every script here looks before it touches anything. It tells you what it found in plain words, prints the exact commands that fix it, and changes nothing itself. You run the fix, not the script.

The problems are organised by difficulty. **Level 1** is the everyday set: the things that stop a server in the first month of the job. Level 2 and level 3 are on the way.

**Linux Command Lab** on YouTube: https://www.youtube.com/@linuxcommandlab

## Level 1

| Level | Problem | What you see | The script | What it does |
| --- | --- | --- | --- | --- |
| 1 | Disk full | `No space left on device` | [`level-1/disk-full/`](level-1/disk-full/) | Finds what is filling the disk: big folders, big files, deleted files still held open, inodes, logs, Docker. |
| 1 | Service will not start | `Job for nginx.service failed` or `status=203/EXEC` | [`level-1/service-wont-start/`](level-1/service-wont-start/) | Reads systemd's own state and exit code, checks the program path, the user and the working directory, then shows the log. |
| 1 | Port already in use | `Address already in use` | [`level-1/port-in-use/`](level-1/port-in-use/) | Finds the process holding the port, shows what it is, and says whether it is bound to every address or only to localhost. |
| 1 | SSH key refused | `Permission denied (publickey)` | [`level-1/ssh-key-refused/`](level-1/ssh-key-refused/) | Checks `.ssh` permissions, whether the `.pub` file matches the private key, and the server settings that block key login. |
| 1 | Permission denied | `Permission denied` when opening a file | [`level-1/permissions-denied/`](level-1/permissions-denied/) | Reads the mode of the file and every folder above it, finds the one component that blocks you, and gives the narrowest fix. |

## How to run

Clone it once:

```bash
git clone https://github.com/AlberHanna/linux-troubleshooting.git
cd linux-troubleshooting
```

Then run the one you need. Every script explains itself with `--help`:

```bash
bash level-1/disk-full/disk-full.sh
bash level-1/disk-full/disk-full.sh /var
bash level-1/service-wont-start/service-wont-start.sh nginx
bash level-1/port-in-use/port-in-use.sh 8080
bash level-1/ssh-key-refused/ssh-key-refused.sh ~/.ssh/id_ed25519 user@server
bash level-1/permissions-denied/permissions-denied.sh /var/log/app.log
```

No installation, no dependencies beyond the normal Linux tools. Every script says which ones it wants.

## The rules these scripts follow

1. **Read-only.** None of them deletes, kills, moves or restarts anything. They print the fix and you decide.
2. **Diagnose first.** The output says what is actually wrong, in plain words, before it says what to do.
3. **Real commands only.** Every flag in here was checked against the tool's own help. No invented options.
4. **The narrowest fix.** For permissions that means the right owner or group, never `chmod 777`.
5. **It says what it did not check.** When a tool is missing or root is needed, the output says so instead of guessing.

## What these scripts do not do

- They do not fix things for you. That is on purpose: on a server you did not build, an automatic fix is a risk, not help.
- They are not a replacement for the manual. `man ` is still the truth.
- They are written for mainstream Linux (Debian, Ubuntu, RHEL, Rocky, Fedora, Arch). On very old or very small systems some checks are skipped and the output says which.

## Adding a problem

One folder per problem, inside the folder for its level (`level-1/`, `level-2/`, `level-3/`), with the script and a `README.md` next to it. The script starts with `#!/usr/bin/env bash`, uses `set -uo pipefail`, and prints sections with a verdict at the end. Then add a row to the table above.

## License

MIT. Use it, copy it, change it.
