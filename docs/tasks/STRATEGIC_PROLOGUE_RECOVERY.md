# Strategic prologue: explicit tactical-save recovery

Scope: experimental isolated strategic-prologue runs, including the two original
slots and generated expeditions. No C++ rule, ordinary campaign save policy,
save schema, tactical replay contract, profile signature, or authored story
outcome changes.

## Observed player problem and correction

In the actual 0.42.11 menu flow, an isolated expedition selected its signed
`union_siege` day-one preparations and fought with the native owner (seed 4239).
Two actual Pause → Save actions produced a genuine signed tactical file at tick
30 and a later one at tick 55. Independent cold process copies then reproduced
the following behavior. These were disposable QA profiles, not author saves.

| Tactical record | Before: actual cold process | With explicit recovery |
| --- | --- | --- |
| Latest tick 55 | Native tick 55, verified, ordinary consumption of the save | Native tick 57 at observation, verified, ordinary consumption, no recovery offer |
| Earlier signed tick 30 replacing the newer file | Native tick 33, unverified; old file consumed | Explicit stale warning, no native replay |
| Unreadable binary at the tactical path | Signed morning tick 0 opened silently; story notice hidden because story closed; bad file retained | Explicit unreadable warning, no automatic restart or file change |

For the stale and corrupt samples, Back left the exact tactical bytes, signed
profile, and journal untouched. Confirm moved exactly those tactical bytes to a
separate archive, then opened verified day 1 MORNING tick 0 from the existing
signed profile. The profile and journal compared byte-for-byte unchanged. The
archive is not another expedition slot, and no new evacuation or reward is
created. The original tactical path is absent after successful relocation.

A future game update can make a tactical file unreadable by design:
`BattleSave.read` requires the build which wrote it. Signed preparation and
strategic campaign saves have their existing independent validation rules. The
warning does not assert that the entire profile or campaign was lost. A valid
latest native save still follows the original resume path, and a native owner's
actual refusal remains a failure, not an excuse to silently open preparations.

## What the player sees

Selecting Continue in the affected prologue presents the reason, the status of
the current signed profile, and the exact confirmed mission, day, and morning
or night when a restart is possible. The two choices are:

* **Back to chapter:** nothing is written or consumed, including if the player
  cancels a queued confirmation before the simulation's safe frame.
* **Keep battle record and open preparations:** explicitly accepts loss of
  tactical progress, not the expedition. The old file is archived before the
  existing preparation deploy is requested.

If safe preservation is not possible (invalid/currently changed signed profile,
directory instead of a file, linked or unreadable source, over the existing
4 MiB tactical cap, blocked archive destination), no automatic restart or
overwriting is allowed. The player can leave the warning and reselect the
expedition. A save that changed after the warning requires a fresh selection
and confirmation; a second warning against stale in-memory preparation data
does not authorize the action either.

An already-owned live battle may be returned to without importing a stale disk
copy. Ordinary story and standalone save behavior remains unchanged.

## Preservation boundary

The offer only reads. The binding includes the exact known selected run,
current signed profile file SHA-256 and latest journal mark, canonical
in-memory profile equality (including saved squad grouping), and exact
mission/day/phase. The signed checkpoint must be a manage phase of the
unfinished strategic-prologue mission, without an existing final receipt.
The tactical file fingerprint is a bounded raw-byte SHA-256, including an
empty interrupted file.

Only confirmed safe-frame admission creates a uniquely named directory under
`user://strategic-prologue-recovery/<run>/` and moves the original file to
`<hash-prefix>-<random>/battle.json`. The source and binding are checked
again after creating that directory, immediately before rename. This uses
the original file on the same normal local user filesystem; it does not
rewrite JSON, alter the original's signature, or clear its anti-rollback mark.
The archive's exact digest and the unchanged current signed profile are checked
after the move. Unexpected post-move inconsistency refuses automatic restart
and retains the archive; it never performs a rollback rename that could
overwrite a new source. Existing archive records are not cleaned or overwritten
by this feature. No hidden storage allocation happens on prompt or Back.

The path is a subdirectory of the game's normal save directory, not a second
selectable campaign. No automatic import of these old/bad tactical records is
provided; an archive can be retained for diagnosis, subject to the existing
build and signature rules.

Actual Linux process-cut proof, separate from unit assertions: using the same
real tick-30 record, emitted the actual confirm action and processed the
safe-frame strategic request. Killed the process with SIGKILL **after the
archive move, before the queued StoryFlow deploy**. A fresh process opened the
same selected profile at verified MORNING tick 0 with no second warning.
Process exit 0; `cmp` of archive, signed preparation, and journal against the
original files each succeeded. This is a process-cut proof, not fsync,
power-loss, simultaneous multi-process-writer, or arbitrary filesystem
atomicity certification.

## Checks

Focused tests in `tests/sim/test_strategic_prologue_recovery.gd` use real menu
selection, signed profile preparation, actual native battle saves, and normal
StoryFlow transitions; they do not manufacture signatures or mark a replay
latest by hand. Adversarial fixtures deliberately replace an isolated test
file with the earlier genuine bytes, broken binary, empty file, directory,
oversized file, or a blocked private archive destination. The foreign-build
case changes only build metadata for the real signed native save and checks
ordinary refusal, explicit recovery, and exact archiving (not replay
compatibility across native ABIs). The changed-profile case legally saves
another actual StoryFlow owner's updated squad grouping and proves stale
consent refuses, until a cold reselect of the latest valid profile. The
existing SaveJournal/BattleSave/StoryFlow policies are not modified.

Layout tests exercise actual projected control bounds and touch target height
at 740×380 and 390×740 in English and Russian, using Godot headless window
transforms. Native runtime and physical Windows/Android rendering of this
new recovery modal are different evidence; this package does not claim a
physical phone test or a continuous human campaign playthrough.

Local commands (Godot 4.7.2, native Linux debug owner):

```
tools/lint.sh --jobs 2
tools/run_tests.sh --jobs=1 --require-native --filter=test_strategic_prologue_recovery,test_strategic_expeditions,test_strategic_battle_ui,test_strategic_expanded_battle_ui,test_strategic_prologue_days,test_battle_save,test_replay_save,test_story_flow
godot --headless --path . res://tools/strategic_play.tscn
```

Exact local results (0.42.11 candidate based on 1696bda; Linux debug
native library SHA-256 beginning f5895e5e):

* Lint: **1389 files clean**, exit 0.
* Focused + adjacent: **36 passed, 0 failed in 248.07s**, shard exit 0,
  including all eight new recovery cases; the injected P2 native failure
  remains an expected test event.
* `strategic_play.tscn`: exit 0, all three tested difficulty variants
  (`-1`, `0`, `1`) reached the goal on day 4, with 53, 60, and 60 fit men respectively. These are automated
  smoke journeys, not human balance approval.

The full suite/CI and release build require the integrated team branch,
not this isolated package.
