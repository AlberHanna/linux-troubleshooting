# Disk full

**You see:** `No space left on device`, writes fail, services stop logging, or the machine starts misbehaving for no obvious reason.

**Script:** [`disk-full.sh`](disk-full.sh)

```bash
bash disk-full.sh              # check /
bash disk-full.sh /var         # check one path
bash disk-full.sh /var 20      # also list the 20 largest files
```

## Why it happens

A disk fills for a few reasons, and they need different fixes:

- **One big thing.** A log file, a database, a backup or a Docker image grew until it took everything.
- **Many small things.** Millions of session files or mail queue files. The space may look fine while the *inodes* are gone, and you still get "No space left".
- **A deleted file that is still open.** The file is gone from `ls`, but a process still holds it, so the space is not free. Restarting that process gives the space back.
- **A different filesystem.** `/var` has its own partition, `/` is full, and the program writing to `/var` fails anyway. `df -h` shows which one is full.

## What it prints

1. How full every filesystem is, and which one holds the path you asked about.
2. Inode usage, with a warning when the inodes are the problem rather than the space.
3. The biggest folders under the path, biggest last.
4. The largest files over 200 MB.
5. Files deleted but still held open (`lsof +L1`).
6. How much the system journal is using.
7. Docker's own disk usage, if Docker is installed.
8. A verdict, then the safe cleanup commands in order of risk.

## What it does not do

It does not delete anything, vacuum a journal, prune Docker or restart a service. Every one of those is printed as a command for you to run after you have read the output. Deleting the wrong folder on a server is not something a script should decide.

## The fix, in short

Old logs first (`sudo journalctl --vacuum-size=200M`), then package cache (`sudo apt clean`), then Docker leftovers, then the big folder it found. If section 5 shows a deleted-but-open file, restart that process and the space returns by itself.
