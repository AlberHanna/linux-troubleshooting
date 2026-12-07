# Permission denied

**You see:** `Permission denied` when reading, writing or entering a file or folder. Sometimes it happens for one user and not another, which is the clue.

**Script:** [`permissions-denied.sh`](permissions-denied.sh)

```bash
bash permissions-denied.sh /var/log/app.log
bash permissions-denied.sh /var/log/app.log alice    # as if you were alice
bash permissions-denied.sh /srv/app                  # a folder
```

## Why it happens

A file's mode has three parts: what the **owner** may do, what the **group** may do, and what **everyone else** may do. Your access is decided by exactly one of those three, chosen in this order: are you the owner, are you in the owning group, are you anyone else.

The part people miss is the folders above the file. To reach `/srv/app/config.yml` you need the `x` bit on `/srv` and on `/srv/app`. A file with `644` still gives "Permission denied" when a folder above it is `700` and owned by someone else. The script checks every component, so it finds the one that is actually blocking.

Two other things can say no even when the mode looks right: an **ACL** (`getfacl`), and **SELinux** (a wrong label). Both are checked.

## What it prints

1. The mode, owner and group of the file, and whether it is a symlink.
2. `namei -l` output: the mode of every folder in the path.
3. What the mode means in plain words, and which of the three parts applies to you.
4. The exact component that blocks you.
5. ACLs, SELinux state, and the immutable flag if it is set.
6. A verdict, then the narrowest fix.

## What it does not do

It does not `chmod` or `chown` anything, and it never suggests `777`. It also cannot see the whole picture when a program runs as another user: check `ps -o user= -p <pid>` and run the script again with that user name as the second argument.

## The fix, in short

Give the file to the right owner (`chown alice:app file`), or to the right group (`chgrp app file` and `chmod 640 file`, then `usermod -aG app alice`), or to one extra person with `setfacl -m u:alice:r file`. For a folder that only needs to be entered, `chmod o+x folder` is enough. `chmod 777` gives write access to every user and every broken service on the machine, and it hides who was supposed to own the file.
