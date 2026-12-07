# Port already in use

**You see:** `bind: Address already in use`, `listen tcp :8080: bind: address already in use`, or a service that starts and dies immediately with no other message.

**Script:** [`port-in-use.sh`](port-in-use.sh)

```bash
bash port-in-use.sh 8080     # who has 8080
bash port-in-use.sh          # every listening TCP port
```

## Why it happens

Two programs cannot listen on the same address and port at the same time. The usual reasons:

- An older copy of your own program is still running, often started by hand in another terminal.
- The service is already running under systemd and something else tries to start it again.
- A different service owns the port (8080 is popular, and so is 3000).
- The port is bound to `0.0.0.0` by something you forgot about, so even `127.0.0.1` is taken.

The address matters. `0.0.0.0:8080` and `*:8080` take the port on every interface. `127.0.0.1:8080` takes it only for local programs, so a second program can still listen on the machine's real IP on the same port.

## What it prints

1. Who is listening on that TCP port, with the address it is bound to.
2. The same port over UDP, if anything is there.
3. The process details: PID, parent, user, how long it has been running, full command line, and the systemd unit it belongs to if there is one.
4. A verdict, then the safe ways to free the port.

## What it does not do

It does not kill anything. `kill -9` on the wrong PID takes down production, and a process started by systemd comes straight back anyway. The script shows you the PID; stopping it is your call.

## The fix, in short

If it belongs to a service: `sudo systemctl stop <service>`. If you need both: change your program's port in its config. If it is a stray process you recognise: `kill <pid>` first, `kill -9` only if it ignores that.
