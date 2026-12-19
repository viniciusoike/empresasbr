# Automation log

One entry per merged issue, in the format set by
[agent-workflow.md](agent-workflow.md#learning-log). Newest entries go last.

## #21 Describe every source in one configuration (2026-10-20)

Stages: run by hand in T3 with the roles in this protocol; the handoffs do
not record the model of each stage. Spec 15:08, tests 15:11, implementation
15:13, mechanics 15:14, review round 1 15:16, fixes 15:18, review round 2
15:20, PR #37 opened 15:20, merged 15:32. About 24 minutes from spec to PR.
Review rounds: reviewer 2 (one blocking finding in round 1, approved in
round 2); CodeRabbit 0 inline comments.
Vinicius touches: approved the orchestrator's decision that a month given to
a non-monthly source aborts; merged the PR.
Went well: the test writer's tests failed for the right reason, and the
implementer changed no existing assertion.
Went wrong: the regression test added in round 1 would also have passed
before the fix, as the implementer noted, so it guards the URL without
proving the bug. A worktree `.git` file produced a check note that does not
appear in the main checkout.
Protocol change: none recorded at the time.

## #33 README with installation and a minimal example (2026-12-07)

Stages: spec by the orchestrator (Opus 5.5); no test stage, because the
issue changes only prose; implementer Opus 5.5 medium, under a minute;
orchestrator fixes and verification. PR #41 merged the same evening.
Review rounds: Sol skipped (README only); CodeRabbit did not review,
because the account's CodeRabbit subscription had lapsed.
Vinicius touches: merged the PR; diagnosed CI with the orchestrator.
Went well: the implementer flagged that the example downloaded the latest
month while querying `2026-09`.
Went wrong: the old example also called `cnpj_estabelecimentos_full()`
without the lookup tables it needs, which only running the code on a
fixture month revealed. GitHub created the CI runs 10 to 15 minutes late,
and macOS jobs were cancelled for lack of runner capacity, so CI looked
broken for about an hour.
Protocol change: for documentation issues, the verification stage runs every
shown example on a fixture month in place of the test stage.

## #34 Vignettes (2026-12-07)

Stages: spec by the orchestrator (Opus 5.5); no test stage, because the
issue adds no package code; implementer Opus 5.5 medium, about two minutes;
orchestrator fixes and verification; Vinicius built `2026-11` on the T7
drive and ran the `data-raw` script (about an hour); visual review Sonnet
5.5; code review Sonnet 5.5. PR #42 merged the same evening.
Review rounds: visual review 1 (four fixes, the rest left as nits); code
review 1, no P0 or P1 findings; CodeRabbit skipped.
Vinicius touches: the real-data build and script run; merged the PR.
Went well: running the `data-raw` script on a fixture month showed that
`abertos_12m` came out `NA` when every start date was missing. Checking the
real CSV against direct counts on the Parquet found a municipality split in
two, because one establishment carries a `uf` that disagrees with its
municipality code; the state now comes from the IBGE code.
Went wrong: the spec named a column that does not exist
(`data_inicio_atividade`, not `data_inicio_atividades`); the implementer
caught it. GPT 6.2 Sol cannot be reached from a plain Claude Code session,
so the code review used the Sonnet fallback. The visual reviewer's browser
tool left a `.playwright-mcp/` folder in the repo, which raised a check
note.
Protocol change: before a real-data output is committed, compare its totals
with a direct count on the build. `.playwright-mcp/` is now ignored.

## #35 pkgdown site (2026-12-07)

Stages: spec by the orchestrator (Opus 5.5); no test stage, because the
issue adds configuration only; implementer Opus 5.5 medium, about two
minutes; visual review Sonnet 5.5 at desktop and phone widths; code review
Sonnet 5.5. PR #45 opened 21:12 UTC, merged 21:59 UTC.
Review rounds: visual review 1 (two fixes, the rest left as nits); code
review 1, two P1 findings, both rejected as deliberate deviations and
recorded in the PR body; CodeRabbit skipped.
Vinicius touches: enabled GitHub Pages; merged the PR.
Went well: the visual review caught a README line that linked the site to
itself and data dictionary tables that overflowed on phones.
Went wrong: `build_site_github_pages()` ignores `destination` and builds to
`docs/` unless given `dest_dir`, which the implementer's local build did not
exercise. The PR conflicted with #44 on the ignore files. After the first
deploy, Pages still served `main` at the root, so every page except the
home page returned 404 until the source was switched to `gh-pages`.
Protocol change: an issue that deploys something is done only when the
deployed URLs are checked, not when the workflow run is green.

## #39 Prepare the 0.1.0 release (2026-12-08)

Stages: not recorded. The issue has no spec or handoff comments, so the
model and time of each stage are unknown. PR #48 opened 00:11 UTC and merged
00:19 UTC, with two commits made a minute before it opened.
Review rounds: none recorded on the PR; CodeRabbit skipped.
Vinicius touches: merged the PR. A separate session then opened PR #49,
which rewrote `NEWS.md` and the `DESCRIPTION` text again, added the package
to the r-universe registry and merged at 02:58 UTC.
Went well: not recorded.
Went wrong: PR #49 replaced the `NEWS.md` summary that PR #48 had merged two
and a half hours earlier, so two PRs prepared the same release.
Protocol change: none recorded at the time.
