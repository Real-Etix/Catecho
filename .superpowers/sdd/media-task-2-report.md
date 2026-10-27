# Media Task 2 report

Implemented the media request/transcript contract, deterministic timestamp grouping and links, and an owned subprocess adapter. Shared ReaderCapture schema keeps version 1 and adds transcript kind.

Red: `./test-reader-media.sh` failed because ReaderMedia.swift and ReaderMediaProcess.swift were missing. Green: focused suite passed request host/scheme/playlist/part validation, regular-file size/symlink rejection, Unicode text and timestamp ordering/limits, exact time/source links, and fake-worker success/failure/timeout/malformed/missing/oversize/symlink/flood outputs. It also checks parent reaping, TERM-ignoring descendants, private-directory removal, cancellation before launch and during work, and a synthetic API key not forwarded. Part 1 canonicalization matches worker omission of default p=1.

`./test-reader.sh`: existing reader core input/Unicode/citations and fake Codex subprocess cases passed. Output clean.

The process uses posix_spawn argument vectors and atomic process groups with unrelated fd closure; private HOME/TMPDIR and allowlisted env; bounded nonblocking drains; regular output opened O_NOFOLLOW and bounded; all exits terminate descendants and reap parent before temporary cleanup. Cancellation waits for detached job cleanup. Native UI and integration with real worker/Codex remain Task3. No public-site success or live media was tested in this task.

### Review fix: await descendant termination before cleanup

- Replaced signal-and-return cleanup with a Darwin `KERN_PROC_PGRP` inspection loop after SIGKILL and launcher `waitpid`. Ownership and the private directory remain held until there are no live group members. Orphan zombies are excluded because only launchd can reap them; the directly owned launcher is always reaped. Failed inspection falls back conservatively to group existence, with no success timeout.
- Removed the test's post-return two-second polling window. Both the already-exited launcher and cancellation fixtures now create 24 synthetic descendants and assert they are absent immediately when `read` completes.
- Red: `./test-reader-media.sh` exited 133 with `Child stopped before read returns: orphan` before the production fix. The single-descendant variant initially passed, demonstrating the scheduling race; increasing synthetic descendants reproduced it.
- Green: `./test-reader-media.sh` exited 0 with both media contract and worker lifecycle PASS lines after the fix. `git diff --check` passed. Only synthetic fixture workers were exercised.

### Review follow-up: immediate descendant assertion accepts orphan zombies

- Test-only refinement uses Darwin `KERN_PROC_PID` to accept either ESRCH or a confirmed zombie immediately after `read` returns. The directly owned launcher still must be absent/reaped. No polling or grace period was added, and a live descendant still fails.
- `./test-reader-media.sh`: exit 0, both contract and worker lifecycle PASS lines. `git diff --check`: passed.
