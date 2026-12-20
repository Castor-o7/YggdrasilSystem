# Five quiet states, for Josh to rule on

Five proposals that each explain why a team is quiet:
- soaring-oasis's four from 12-17 and 12-18;
- rugged-gull's LIMITED, from 12-20.

The feed already carries every fact below (YGG-82, YGG-84); nothing is drawn. Each yes is a drawing change only.

Since they were proposed, we learned why sessions go quiet (`~/src/rally/docs/muster/0xF-findings/wake-none-after-limit.md`):
- **A turn that ends on the usage limit** parks its session. That's most of what read as "deaf".
- **a1 "deaf for days"** was the Mac asleep between waits. No message to it ever failed.

So: **five become three**, and LIMITED has a second face once its reset has passed.

| State | The fact | Label | Mock | Recommend |
|---|---|---|---|---|
| **LIMITED** | `session.usage_limited` {since, until}; `usage_limited.all` | `LIMITED · 08:00` | [limited](limited-mock.png) | **Yes, first.** |
| **PAST RESET** *(variant of LIMITED)* | still limited, `until` passed; Rally's `past_limit_reset` | `PAST RESET · 08:00` | as LIMITED, warm | **Yes, with it.** |
| **ALL IDLE** | `crew_idle.since_ms` | `ALL IDLE SINCE 21:55` | [crew idle](crew-idle-mock.png) | **Yes.** |
| **QUIET JOB** | `effort.newest_child_ms` (new within minutes) | `QUIET JOB <TEAM>` | [quiet job](quiet-job-mock.png) | **Yes, with ON CI.** |
| **WAITING ON CI** | `effort.bounded.what`: wait-green, gh checks | `ON CI <TEAM>` | [on CI](on-ci-mock.png) | **Merge into QUIET JOB.** |
| **DEAF** | `session.deaf_s`; `deaf` | `DEAF <TEAM>` | [deaf](deaf-mock.png) | **Drop.** |

## Why each

- **LIMITED.** A team on its limit isn't stuck and can't be woken; it rests until the reset.
  - **Today:** the running cockpit says STUCK and CAN'T BE WOKEN for such a team, in warm caution.
  - **Proposed:** its line reads `LIMITED · 08:00`. When every team is limited, the disc's one line reads `ALL AT LIMIT · 08:00`.
  - **Reset time:** a time of day, never a countdown. With no reset known, just `LIMITED`.
  - **Still to change behind it:**
    - main's helper already drops STUCK for a limited team (YGG-84);
    - CAN'T BE WOKEN comes from Rally's stall table, which needs a small RAL story to say limited instead.
  - **The mock** shows the words only. rugged-gull's proposal also stops the bud's breath and dims it a step.
- **PAST RESET.** The reset came and the session didn't move. Nothing resumes it but its operator's prompt (chipper-chipmunk, 12-20: reset 08:00, still parked at 13:00).
  - So the word changes and the bud turns warm, as for anything that needs you; the disc's line becomes `PAST RESET · <TEAM>`.
  - Rally's stall row says the same (`past_limit_reset`, RAL-258); today's cockpit already shows it as `PAST LIMIT RESET`.
  - Without it, `LIMITED · 08:00` at 13:00 would be the new way of nobody knowing why nothing moves.
- **ALL IDLE.** One dim line under the disc when nothing in the rally moves and nobody is limited.
  - When everyone is limited, LIMITED's line takes its place: the same quiet, with its cause.
- **QUIET JOB, with ON CI.** Both mean *working, just silent*: a fresh child process, or a bounded wait on CI.
  - One treatment: a dim line, a calm ring, no STUCK. Only the word differs.
  - Past the job's bound, or with its newest child 15+ min old, the stuck rule applies again.
- **DEAF.** Drop it.
  - Its two real causes are now told apart: the limit (LIMITED) and a sleeping Mac (nothing to do).
  - A session that holds a claim and truly can't be woken is already CAN'T BE WOKEN.
  - Drawn, DEAF would light every night the Mac sleeps.

Rendered headless from main f6c86e85's cockpit, on the calm scenario. The words were set by a probe that wasn't committed.
