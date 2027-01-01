# empresasbr agent workflow

Agents build the remaining roadmap of empresasbr. Vinicius approves the issues
before work starts and merges every PR. Nothing reaches `main`, a release or
the public data host without that review.

The project has two goals. The package should reach a working release, and
the runs should show how much of R package work can be delegated. Every
issue therefore leaves a short log entry, and the protocol changes after
each retrospective.

## Roles

| Stage | Who | Model and effort |
|---|---|---|
| Draft issues and specs | Orchestrator | Opus 5.5, this thread |
| Write failing tests | Test writer | Opus 5.5, medium |
| Implement | Implementer | Opus 5.5, medium |
| Review before the PR | Reviewer | GPT-6.1-Sol, high |
| Review rendered output (pkgdown, vignettes) | Visual reviewer | Sonnet 5.5, with computer use |
| NEWS, `devtools::document()`, AIR, small docs | Mechanic | Haiku 5.5 |
| Review the PR on GitHub | CodeRabbit | Default model, repo config |
| Approve issues, merge PRs | Vinicius | |

The test writer and the implementer run as separate tasks. The implementer
does not see how the tests were written, only the tests themselves, so it
cannot shape the tests around its code.

## Lifecycle of one issue

1. **Issue.** The orchestrator drafts the issue from `ROADMAP.md`. It holds
   the goal, acceptance criteria, likely files, a test plan and what is out
   of scope. Vinicius approves the backlog in one batch (gate 1).
2. **Spec.** On the day of work, the orchestrator rereads the issue against
   the current `main` and posts the final spec as an issue comment.
   - A spec that deletes files also lists valid files that look wrong, and
     its tests show that they stay.
   - A fix to a DuckDB option or to path handling checks every DuckDB read in
     the package.
3. **Tests.** The test writer adds failing tests on a new branch,
   `agent/issue-<n>-<slug>`. The tests must fail because the feature is
   missing, not because of a syntax or fixture error. It commits and posts a
   handoff comment.
4. **Implementation.** The implementer makes the tests pass. If a test is
   wrong, it may change it, but it must list each changed test and the
   reason in its handoff. Deleting a test stops the run.
5. **Mechanics.** The mechanic runs `devtools::document()` and `air format
   .`, and adds the NEWS entry.
6. **Review.** The reviewer checks the branch against the spec and the
   checklist below. The implementer addresses each finding. At most two
   rounds; unresolved points go to Vinicius in the PR body.
7. **PR.** The implementer opens the PR. CodeRabbit reviews it. The
   implementer answers every CodeRabbit thread, either with a fix or with a
   reason, and never resolves a thread without a reply.
8. **Merge.** Vinicius reviews and merges (gate 2). The orchestrator writes
   the log entry.

## Handoff format

Each stage posts one issue comment with the same four parts.

```
Stage: tests | implementation | review round N | mechanics
Done: what changed, in two or three sentences
Evidence: commands run and their result (test counts, check summary)
Open: questions, risks, or "none"
```

## Definition of done

These checks run on every issue. They are the cheap level: mocked network,
small fixtures, a few minutes.

- `devtools::test()` passes, and no test touches the network or the user
  cache.
- `devtools::check()` returns 0 errors and 0 warnings; each note is
  explained in the PR.
- `air format .` leaves no diff.
- Exported functions have roxygen docs with a runnable example or
  `\dontrun{}` with a reason.
- `NEWS.md` has a one-line entry starting with a past-tense verb.
- GitHub CI (`R-CMD-check.yaml`) is green.

A full month build (about 7 GB of ZIPs, 16 GB peak disk, hours) never runs
from an agent. When a change affects real-data handling, such as encodings,
layouts, deduplication or the manifest, the PR says so. Vinicius then decides
whether to dispatch `build-month.yaml` before merging.

## macOS CI pilot

Pull requests and pushes to `main` run Air and check the package on Linux, with
R-devel, the release and the previous release, and on Windows.
The same workflow runs the macOS ARM64 check on Wednesdays and on demand.
Use the on-demand check for changes that affect macOS and before tagging a
release or submitting to CRAN. Select the branch with the candidate commit
in **Actions → R CMD check → Run workflow**, or run:

```sh
gh workflow run R-CMD-check.yaml --ref <candidate-branch>
```

Confirm the run checked the candidate commit and passed. If GitHub reports
that a hosted runner never acquired the job, retry that job once. Record a
second capacity cancellation separately from a check that ran and failed.
Track macOS runner acquisition and time to complete PR checks over four weeks
before deciding whether to use this workflow elsewhere.

## Review checklist

The reviewer and CodeRabbit both use this list.

- The change meets every acceptance criterion and nothing outside scope.
- Tests cover the failure cases in the spec, not only the happy path.
- Identifiers (`cnpj_basico`, `cnpj_ordem`, `cnpj_dv`, CEP, codes) stay
  character.
- Free-text fields are not cleaned.
- Key duplicates with conflicting values are kept and reported; the build
  never picks a winner.
- The faithful Parquet layer only changes for objective defects, and each
  fix is counted in the manifest.
- Source configuration stays in one place.
- User messages use `cli`; code follows the tidyverse style and the native
  pipe.

## Hard limits

Agents never do any of the following.

- Merge a PR, push to `main`, force-push, or tag a release.
- Upload to R2, OneDrive or any public host, or read credentials.
- Run a full month build or dispatch `build-month.yaml`.
- Edit `docs/storage-and-retention.md` or the design principles in
  `ROADMAP.md`.

## Stop rules

An agent stops and reports to the orchestrator when any of these happens.
The orchestrator then asks Vinicius.

- The spec is ambiguous, or the code on `main` contradicts it.
- The work needs a file or decision outside the issue's scope. The agent
  proposes a new issue instead of doing it.
- The review loop reaches its second round with open blocking findings.
- CI stays red after two fix attempts.
- A test needs deleting.

## Daily cadence

The daily run is off. Nothing is scheduled, and Vinicius starts each issue or
batch by hand. The decision dates from 2026-12-25, because the issues left
after that day's batch wait for the R2 setup (#28). Agents do not schedule the
run unless Vinicius asks for it.

When the run is on, it starts once per day, at 11:50 local time, and picks the
next approved issue whose dependencies are merged. Approved issues carry the
`agent-ready` label; issues labeled `needs-vinicius` are skipped until Vinicius
removes the label. The run skips the day when two PRs already wait for review,
so the review queue never grows faster than Vinicius can read it.

Real data lives on the external drive, under
`/Volumes/T7 Touch/bases-de-dados/empresasbr/`; the repository lives on the
internal disk. A local `.Rprofile`, kept out of git, points
`empresasbr.cache_dir` there when the drive is mounted. Any step that reads
real data checks that the drive is mounted and stops with a log entry if it
is not.

## Learning log

After each merge, the orchestrator appends one entry to
`docs/automation-log.md`.

```
## #<n> <title> (<date>)
Stages: models used, and wall time per stage
Review rounds: reviewer N, CodeRabbit comments N (fixed / answered)
Vinicius touches: every time a human had to step in, and why
Went well:
Went wrong:
Protocol change:
```

After the third issue and then weekly, Vinicius and the orchestrator read
the log together and change this protocol.

## Backlog

The remaining roadmap is split into issues in
[agent-backlog.md](agent-backlog.md). Once approved, each entry becomes a
GitHub issue and the file records its number.

## Pilot

The pilot runs the first three backlog entries, started by hand.
`.coderabbit.yaml` holds the review checklist as path instructions. Three
things get verified during the pilot, because they
depend on T3 behavior rather than on this protocol.

- How the branch passes between the test writer and the implementer, since
  each delegated worktree starts from the parent's local commit.
- Whether GPT-6.1-Sol can read the branch and post comments, or needs the
  diff passed in its prompt.
- How long each stage takes, to set the daily run time.
