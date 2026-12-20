# YGG-83: a lamp for the backups

From the watchman, after rugged-gull's read of the first weekly restore check (12-20). Murph's nightly
database dump and its weekly restore check (Rally RAL-217 and RAL-257: `scripts/murph/db-backup.sh` and
`restore-check.sh`) each write a status file in `~/.local/state/db-backups`. Until now nothing read them,
so a failed backup or restore check reached nobody.

The lamplighter's health report (`helper/lamplighter_health.py`) reads both files, and both units' last
results, and adds a ninth lamp, `backups`:
- **lit**: the last dump is under 26 hours old, the last restore check is under 7 days and 6 hours old
  and `ok`, and neither unit's last run failed.
- **dark**, with the first problem as its reason:
  - a unit's last run failed (`db-backup.service's last run failed (exit-code)`). db-backup keeps its
    last good status when it fails, so the unit's result is what shows the failure at once;
  - the restore check failed (`the restore check failed: …`, its own `failed` text, from RAL-257);
  - a stale file (`stale: the last backup is 27 h old`, `stale: the last restore check is 7 days old`);
  - a missing file (`stale: no backup has run`).

**For the lamplighter alone,** the report also carries:
- `problems`: every problem, not just the first;
- `backup`: the last good run, and Rally's head at that run;
- `restore`: the run checked, `ok`, and `proven`. `proven` lists RAL-257's proofs, or says
  `tables only` for a check from before RAL-257, which still lights the lamp.

A dark backups lamp is the lamplighter's to raise, as any lamp of theirs: a caution with the problem, its
line under the disc (`BACKUPS · STALE: THE LAST BACKUP IS 27 H OLD`).

**Checked:**
- headless, with scratch XDG dirs: `tools/lamplighter_probe.tscn` ("lamplighter_probe: PASS (0 failed)",
  including the new dark-backups case) and `tools/rally_probe.tscn` ("113 checks, 0 failed"), both with
  0 SCRIPT ERROR;
- `helper/test_yggrally.py`.

**No stills were made:** they need the virtual KWin run that YGG-81's had. The ring now has nine arcs.

**Not in this story:**
- installing the reporter, which is the lamplighter's;
- an `OnFailure=` on the units, which is Josh's (root).
