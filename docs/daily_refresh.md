# Daily data refresh (GitHub Actions)

`.github/workflows/daily-refresh.yml` keeps `public/data` current without a
local machine.

## What a run does

Every day at 08:00 UTC, or when started by hand:

1. Checks out `main` and sets up Python 3.10 with `pipeline/requirements.txt`.
2. **Ingest:** `ingest.py --year <current UTC year> --session-name Race,Qualifying --skip-exported`.
   The runner has no `data/` folder, so `--skip-exported` downloads only the
   sessions that have no file in `public/data/sessions/` yet. It also refreshes
   this year's and next year's schedule. Sessions are only taken once they
   ended at least 24 hours ago.
3. **Build:** `build.py` at its default scope. The checks judge only the
   sessions downloaded in this run, and a race that isn't in
   `docs/reference/official_race_results.csv` yet is only a warning.
4. **Export:** `export.py` writes the new session files and updates `index.json`.
5. **Commit:** only if something under `public/data` changed. The commit is
   made as `github-actions[bot]` and pushed to `main`; its message names the
   new sessions, e.g. "Add 2026 Lusail Qualifying (11424), 2026 Lusail Race (11428)".
   Only `public/data` is committed.

A run with nothing new ends at step 5 with "No changes in public/data;
nothing to commit." On a race weekend, the Monday run usually adds both
sessions. Qualifying alone can arrive on Sunday: the weekend's entry list then
comes from the race's driver list (see `cleaning_rules.md`, "Partial data").

## When something fails

Any failing step stops the run before the commit step, so nothing is pushed.
This covers an ingest error, a FAIL check in `build.py` (exit status 1) and an
export error. The run shows red in the Actions tab. Each run's quality report
is attached as the **quality-report** artifact, with the failing check and
example rows. Fix the cause, then start a manual run.

The report is written to the runner's temp folder (`build.py --report-path
"$RUNNER_TEMP/quality_report.md"`), not to the tracked `docs/quality_report.md`,
so a run modifies no tracked file outside `public/data`. (The first real run
failed at the push: build.py had rewritten `docs/quality_report.md`, and
`git pull --rebase` refused to run with that unstaged change. The pull now also
uses `--autostash` as a safeguard, and the commit step warns if any tracked file
outside `public/data` is modified.)

Tested locally with the workflow's steps on a fresh clone with no `data/`
(6 December 2026):

| Case | Result |
|---|---|
| No new sessions | 54/54 checks, no changes, no commit |
| New weekend (Las Vegas 2026 Q + race) | 54/54 checks, 2 new files, byte-identical to the local export, committed with the message above |
| A broken lap (0 s) in the new race | `fct_laps_impossible_times` failed, build exit 1, nothing exported or committed |

## Running it by hand

Actions tab → **Daily data refresh** → **Run workflow** → branch `main`:

- Leave **session_keys** empty for a normal run, the same as the schedule.
- Or enter session keys (e.g. `11424,11428`) to re-download and re-export
  those sessions with `--force`, from any season. Use this when OpenF1 corrects
  a session's data after it was exported.

Only one run happens at a time. A run started while another is going waits
for it to finish.

## GitHub pauses the schedule after 60 days of inactivity

GitHub disables scheduled workflows in a public repository after **60 days
without repository activity**. The workflow's own commits count as activity,
but it commits only when there is new data. After the last 2026 race (Abu
Dhabi, 6 December, committed around 8 December) the next is the 2027 season
opener (Bahrain, 14 March 2027), more than 60 days later. So the schedule will
likely be paused around early February 2027.

**Before the 2027 season**, check the Actions tab. If GitHub shows
"This scheduled workflow is disabled", choose **Enable workflow**. Any push to
the repository before the 60 days run out also resets the clock. The workflow
needs no change for a new season: it ingests the current UTC year, so from
1 January it follows 2027.

Also add each new race's official result to
`docs/reference/official_race_results.csv` when convenient. Until then the
`fct_results_races_in_reference` check warns, but nothing fails.
