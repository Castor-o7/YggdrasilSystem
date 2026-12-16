# 05 — The first live voyage

A runbook for M6's last piece: Josh picks a destination and watches the
voyage from open to berth (YGG-36).

## 0. Build the cockpit

The cockpit Josh runs is `~/Documents/Grimoire/YggdrasilSystem/dist/linux/YggdrasilSystem.x86_64`,
started with no arguments. Before the voyage, build it from main, with the
yggapps and yggrally helpers beside it:

    cd ~/Documents/Grimoire/YggdrasilSystem
    git pull --ff-only
    tools/build_app.sh        # helper/build.sh, the export, the helpers beside it

The build swaps `dist/linux` by rename, so a running cockpit keeps flying
the old one until it's quit and started again (Q, then step 3).

## 1. Name the destination

In the watchman's TUI, Josh says where we're going and what the work is:
"Open a rally to <destination>, on <projects>." The destination is the
rally's name, shaped `0xD Hearth: what for`. Its first word is the rally's
number on the chrono; the plate shows the rest, split at the colon.

## 2. The watchman opens the rally

Only one rally is open at a time. The watchman closes 0xC first, once YGG's
roadmap is done: `rally close-rally --note "YGG's roadmap done"`.

    rally open-rally --name "0xD Hearth: what for" --project YGG --project RAL \
      --team <nickname> --team <nickname>

The watchman writes or chooses each project's roadmap (`<PREFIX>-0`) and
assigns the teams. Teams join later with `rally rally-session`, and
projects with `rally rally-project`.

## 3. Start the cockpit in rally mode

    dist/linux/YggdrasilSystem.x86_64 -- --rally

Or press R in a running cockpit. The helper reads the service with the
viewer's read-only pairing, `~/.config/rally/viewer.json`. Without it the
chrono says RALLY · NO LINK and the tree stays bare.

## 4. What Josh sees

| Moment | On screen |
|---|---|
| Linking | Chrono: RALLY · LINKING, then `RALLY 0xD · T+00:00`. |
| Depart | From a berth (the morning after a close) the ship departs under the destination's plate, then the gate. Under way, the gate alone carries the plate (YGG-34, YGG-35). |
| Started late | Started mid-rally, the cockpit skips the gate: a cruise leg, already under way. |
| Cruise | The tree grows a branch per team. The pace is the crew: a quarter throttle for each team running a job, full at four (YGG-31). |
| Landings | A merge is a warp, at most one every 10 minutes; the rest fold into it. |
| Operator needed | An urgent inbox item: a squall, then a hold until it's answered. |
| Rest | No team has run or landed for 5 minutes: the ship rests, idle with the engine off, not berthed. The first job or landing wakes it into cruise (YGG-32). |
| Feed lost | The tree freezes as it was, then dims; the chrono says RALLY · NO LINK. |

## 5. End the voyage

    rally close-rally --note "<why: done, or stopped for the day>"

The ship makes its arrival and berths. It stays berthed until the next
rally opens.

## Dry run

    dist/linux/YggdrasilSystem.x86_64 -- --rally-scripted voyage_day --rest-after=15

plays the same day in 110 s. `tools/voyage_shots.tscn` plays it with the
same flags and keeps these stills (first-voyage/, log in log.txt), taken
on main at 0c66c9e plus this story:

| t | Still |
|---|---|
| 8 s | [The gate, with the plate](first-voyage/008-gate.png) |
| 30 s | [Cruise, four teams at work](first-voyage/030-cruise-four-teams.png) |
| 54 s | [Rest: every team idle 15 s](first-voyage/054-idle-rest.png) |
| 85 s | [Cruise, one team woke it](first-voyage/085-cruise-one-team.png) |
| 113 s | [Arrival: the rally closed, teams parked](first-voyage/113-arrival.png) |
| 150 s | [Moored](first-voyage/150-idle-moored.png) |
| 163 s | [Next morning: the departure, with the plate](first-voyage/163-departure.png) |
