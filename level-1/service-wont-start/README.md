# Service will not start

**You see:** `Job for nginx.service failed because the control process exited with error code`, `status=203/EXEC`, a service that restarts in a loop, or one that is `active (exited)` and does nothing.

**Script:** [`service-wont-start.sh`](service-wont-start.sh)

```bash
bash service-wont-start.sh nginx
bash service-wont-start.sh --list            # everything currently failed
bash service-wont-start.sh --user gpg-agent  # a user service
```

## Why it happens

systemd already knows the answer and stores it in two places: the exit code of the last run, and the log. The exit code alone narrows it down a lot:

| Code | Meaning |
| --- | --- |
| `203/EXEC` | systemd could not run the program: wrong path, missing file, not executable, or a bad `#!` line. |
| `200/CHDIR` | The `WorkingDirectory=` in the unit does not exist. |
| `217/USER` | The user in `User=` does not exist on this machine. |
| `233/NOTUNIX` | The file it tried to run is not something systemd can execute. |
| `226/NAMESPACE` | systemd could not set up the sandbox the unit asks for. |
| `1/FAILURE` | The program started and then failed on its own. Read its log. |

The other common cause is not in the code at all: you edited the unit file and did not run `systemctl daemon-reload`, so systemd is still using the old copy.

## What it prints

1. `is-active`, `is-enabled`, `is-failed`, and the status block.
2. The exit code, decoded into the table above.
3. The unit file lines that matter, and whether the program, working directory and user it names actually exist.
4. The last 40 log lines for that service.
5. A verdict, then the fix commands in the order that usually works.

## What it does not do

It does not start, stop, restart, enable or edit anything. Restarting a broken service just moves the failure a few seconds later, and a script that "fixes" a service it does not understand is worse than no script.

## The fix, in short

`journalctl -xeu <name>` for the full story, `systemctl daemon-reload` after any unit edit, then fix the cause the log names. If the log says `Address already in use`, that is a different problem: see [`port-in-use/`](../port-in-use/).
