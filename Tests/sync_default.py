#!/usr/bin/env python3
"""The welcome leaves disabled iCloud and Handoff preferences untouched,
on a new install and on one with saved choices (SyncDefault.swift).

Build first (`./build.sh debug`), then `python3 Tests/sync_default.py`.
It uses split_view.py's harness: started hidden in a world of its own,
driven through ./bench's socket, everything removed afterwards.

CloudKit is never reached: a test run can't (ICloudSync.available is false
in every SEARCH_PROBE run), so "on" here is the choice kept, waiting, with
nothing running. What syncs once it runs is ICloudSyncTests and
icloud_two_macs.py.
"""
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("sync-default")
sv.APP = str(sv.ROOT / "build" / "x.app")

t = sv.T()
def state(**extra): return sv.cmd({"do": "icloud", **extra})
def nothing_runs(s): return (s["on"], s["stored"], s["scheduled"], s["engine"], s["file"]) == (False, False, False, False, False)
try:
    # A new install: no line at all but the bench's.
    sv.setup()
    subprocess.run(["defaults", "delete", sv.SUITE, "welcomed"], capture_output=True)
    sv.launch()
    s = state()
    t.ok("a fresh world is a new install", s["new"] is True, s)
    t.ok("the welcome is up", s["welcoming"], s)
    t.ok("nothing syncs while the welcome is up", nothing_runs(s), s)
    t.ok("nothing handed off while the welcome is up", (s["handoff"], s["handoffStored"], s["offered"]) == (False, False, False), s)

    # Quit during the welcome: nothing has happened, and it comes back.
    sv.quit(); sv.launch()
    s = state()
    t.ok("quit during the welcome: still new, the welcome again", s["new"] and s["welcoming"], s)
    t.ok("quit during the welcome: nothing synced", nothing_runs(s), s)
    t.ok("quit during the welcome: Handoff still off", (s["handoff"], s["handoffStored"]) == (False, False), s)

    # Leaving the welcome must not apply defaults for hidden switches.
    s = state(leave=True)
    t.ok("leaving the welcome does not enable or store sync", nothing_runs(s) and not s["welcoming"], s)
    t.ok("nor Handoff", not s["handoff"] and not s["handoffStored"] and not s["offered"], s)
    sv.quit(); sv.launch()
    s = state()
    t.ok("next launch: no welcome or stored defaults", s["new"] and not s["welcoming"] and nothing_runs(s)
         and not s["handoffStored"] and not s["handoff"], s)

    # A new install that turns both off in the welcome.
    sv.setup()
    subprocess.run(["defaults", "delete", sv.SUITE, "welcomed"], capture_output=True)
    sv.launch()
    s = state(leave=True, sync=False, handoff=False)
    t.ok("both turned off in the welcome stay off", nothing_runs(s) and s["handoff"] is False and not s["welcoming"], s)

    # An install from before, sync off: nothing changes on its own.
    sv.setup(**{"passkeys.for": True})
    sv.launch()
    s = state()
    t.ok("a world from before is existing", s["new"] is False and not s["welcoming"], s)
    t.ok("its sync stays off", nothing_runs(s), s)
    t.ok("its Handoff stays off", (s["handoff"], s["handoffStored"]) == (False, False), s)
    # The bench can still render historical cards explicitly.
    rows = sv.cmd({"do": "news", "rows": True})
    t.ok("the historical card offers Sync with iCloud first, then Handoff",
         rows["first"][:2] == ["Sync with iCloud", "Handoff to your iPhone"], rows)
    t.ok("and not again under earlier versions",
         not {"Sync with iCloud", "Handoff to your iPhone"} & set(rows["earlier"]), rows["earlier"])
    shot = str(Path(sv.SUPPORT) / "card-probe.png")
    t.ok("the card drawn off screen", "saved" in sv.cmd({"do": "news", "path": shot}), shot)
    sv.quit(); sv.launch()
    s = state()
    t.ok("next launch: still off", nothing_runs(s) and s["handoff"] is False, s)

    # An install from before, sync on: stays on, and the card doesn't ask.
    sv.setup(**{"passkeys.for": True, "icloud.sync": True, "handoff": True})
    sv.launch()
    s = state()
    t.ok("existing with sync on stays on", (s["new"], s["on"], s["stored"], s["handoff"]) == (False, True, True, True), s)
    sv.cmd({"do": "ui", "welcome": True})
    s = state(leave=True, sync=False, handoff=False)
    t.ok("hidden switches cannot erase older choices", s["on"] and s["stored"] and s["handoff"] and s["handoffStored"]
         and not s["welcoming"] and not s["scheduled"] and not s["offered"], s)
    rows = sv.cmd({"do": "news", "rows": True})
    t.ok("the card doesn't offer what is on",
         not {"Sync with iCloud", "Handoff to your iPhone"} & set(rows["first"] + rows["earlier"]), rows)
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
