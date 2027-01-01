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

## #23 Encode the Simples layout and build fixtures (2026-12-24)

Stages: spec by the orchestrator (Opus 5.6) 02:49 UTC, tests Opus 5.6 02:53,
implementation Opus 5.6 02:54, check Sonnet 5.6, review Fable 5.2 02:58. PR
#51 opened 03:01, merged 16:09.
Review rounds: reviewer 1 (approved; one non-blocking finding, rejected);
CodeRabbit skipped.
Vinicius touches: merged the PR.
Went well: the spec asked for one fixture row per case in the spike notes, so
the reviewer could check each case in the CSV itself.
Went wrong: the reviewer reported a missing test that already existed in two
files. GitHub had no macOS runner and cancelled that check three times.
Protocol change: Opus 5.6 writes, Sonnet 5.6 checks and Fable 5.2 reviews.
Vinicius chose these models for milestone 0.2.0.

## #25 Encode the ECF layouts and build fixtures, part 1 (2026-12-24)

Stages: same models as #23. Spec 02:49 UTC, tests 02:52, implementation
02:54, review 02:58, fixes 03:01. PR #52 opened 03:01, merged 16:11.
Review rounds: reviewer 1 (approved; two non-blocking findings, fixed);
CodeRabbit skipped.
Vinicius touches: approved the download of the new Imunes e Isentas file;
merged the PR.
Went well: the spec stage compared the source with the spike and found that
one file had changed layout on 2026-12-08. The PR covered only the other three
files, and the issue stayed open.
Went wrong: the spike's measurements were out of date after nine days.
Protocol change: before the spec of an issue that reads a source file, compare
its listed size with the recorded one.

## #24 Download, build and query Simples (2026-12-24)

Stages: same models. Spec 16:12 UTC, tests 16:18, implementation 16:22,
review 16:31. PR #54 opened 16:37, merged 17:15.
Review rounds: reviewer 1 (approved, no findings); CodeRabbit skipped.
Vinicius touches: merged the PR.
Went well: the check stage built a generated file of 51 million rows, so size
and memory were known without downloading the real one.
Went wrong: nothing in this issue. It showed that the scripts in `tools/` had
failed since #21 (see #53).
Protocol change: none.

## #53 Month build and spike scripts fail since the configuration was renamed (2026-12-24)

Stages: tests and fix by the orchestrator (Opus 5.6), review Fable 5.2 16:41
UTC. PR #55 opened 16:38, merged 18:52.
Review rounds: reviewer 1 (approved; two non-blocking findings, one fixed and
one left as an older problem); CodeRabbit skipped.
Vinicius touches: chose a separate PR for the fix; merged it.
Went well: the new tests run both scripts on fixtures with a mocked network.
Went wrong: #21 broke the scripts in October. No test ran them, so nobody
noticed for two months.
Protocol change: when an issue renames an internal object, search `tools/` and
`data-raw/` as well as `R/` and `tests/`.

## #26 Download, build and query ECF tax regime files (2026-12-24)

Stages: same models. Proposal 02:49 UTC, approved by 16:16, final spec 17:17,
tests 17:30, implementation 17:38, review 17:53, fixes 17:59. PR #56 opened
17:59, merged 19:34.
Review rounds: reviewer 1 (one blocking and three non-blocking findings, all
fixed); the orchestrator checked the fixes without a second review;
CodeRabbit skipped.
Vinicius touches: approved the snapshot layout and the download of the three
Lucro files; told the orchestrator to merge without the macOS check.
Went well: the real files matched the spike's row count and the source values.
Went wrong: the reviewer's fix for stale Parquet files was not enough, because
curl gives a ZIP the source's date; the implementer found this by testing it.
GitHub cancelled the macOS check five times.
Protocol change: when an issue changes how real data is read, ask to test the
smallest real file before the PR opens.

## #25 Encode the ECF layouts and build fixtures, part 2 (2026-12-24)

Stages: same models. Proposal 16:41 UTC, decision 17:52, final spec 19:35,
tests 19:46, implementation 19:52, review 20:00. PR #58 opened 20:02, merged
22:28.
Review rounds: reviewer 1 (approved, no findings); CodeRabbit skipped.
Vinicius touches: chose to pad the six-digit `cnae` codes and count them in
the manifest; merged the PR.
Went well: the real file was profiled before the spec, so the padding rule was
decided before any code. The built table equals the source after padding.
Went wrong: nothing in this issue.
Protocol change: none.

## #27 Add Simples, MEI and tax regime helpers (2026-12-24)

Stages: same models. Proposal 19:36 UTC, decision 19:39, final spec 20:52,
tests 21:00, implementation 21:05, review 21:13, fixes 21:17. PR #59 opened
22:30, after #58 merged, and merged 22:42.
Review rounds: reviewer 1 (approved; three non-blocking findings, two fixed
and one that needed no change); the orchestrator made and checked the fixes
without a second review; CodeRabbit skipped.
Vinicius touches: chose to join several regimes of one year in one value;
merged #58, which this branch needed; told the orchestrator to merge without
the macOS check.
Went well: on the real files, the regimes for 2024 equal those of an
independent SQL query, and the row counts did not change.
Went wrong: `cnpj_add_simples()` ran only on generated data before the merge.
A test on the real `Simples.zip` of `2026-11`, later the same day, found no
wrong values. It also showed that the build shuffles the rows, which makes the
Parquet file 340 MB instead of 189 MB.
Protocol change: none.

## #60 Stop queries of partial tables (2026-12-24)

Stages: tests and implementation by Opus 5.6 (medium), orchestrator Opus 5.6.
Final spec 22:47 UTC, tests 22:58, implementation 23:02, review 23:10. PR #74
opened 23:10, fixes 23:25, merged 00:14.
Review rounds: before the PR, Fable 5.2 on the code and Sonnet 5.6 on the
behavior; on the PR, GPT-6.2-Sol with one re-review (three findings, two fixed
and one out of scope); CodeRabbit skipped.
Vinicius touches: chose this issue; asked the orchestrator to merge.
Went well: a killed build and an HTTP server were tested with real processes.
Went wrong: the spec missed an interrupted `overwrite = TRUE`, after which the
next build marked old and new files as one complete table. Fable and Sonnet
both found it. Sol found a second path to the same state.
Protocol change: none.
Follow-up without an issue: a lazy query opened before a rebuild can read old
and new files together. A fix needs a separate path for each build.

## #61 Install httpfs for remote reads (2026-12-24)

Stages: same models. Final spec 00:15 UTC, tests 00:17, implementation 00:19.
PR #75 opened 00:20, fixes 00:37, merged 00:58.
Review rounds: Sol 1 (three findings, two fixed and one rejected); CodeRabbit
skipped.
Vinicius touches: asked for the update of the local R packages and for the
merge.
Went well: a real installation with an empty home directory showed the bug on
`main` and the fix on the branch.
Went wrong: the first real test used only duckdb 1.5.5, while CRAN had 2.0.1.
The orchestrator noticed it after the review and then tested 1.4.4, 1.5.4 and
2.0.1 as well. GitHub cancelled the macOS check once, for lack of machines.
Protocol change: when a change depends on how another package behaves, test
the oldest version that `DESCRIPTION` allows and the current CRAN version.

## #62 and #69 Lock builds, detect replaced ZIPs and clear leftovers (2026-12-25)

Stages: same models. Final spec 00:44 UTC, amended 00:49, tests 00:57,
implementation 01:01. PR #76 opened 01:02, fixes 03:14 and 03:19, merged 04:26.
Review rounds: Sol 1 (five findings, four fixed and one rejected) and one
re-review (three findings, all fixed); CodeRabbit skipped. Sol did not review
the last commit, because the protocol allows one re-review.
Vinicius touches: grouped the two issues; approved the split of the open issues
between threads; asked for the merge.
Went well: two real builds at once and a build killed with `kill -9` behaved as
specified. The CRC-32 of the 16 real ZIPs of `2026-11` takes 0.2 seconds.
Went wrong: the first spec told the build to delete everything in `.tmp`,
including recovery files that an earlier fix keeps on purpose. An existing test
showed this while the new tests were being written. The first cleanup also
followed symbolic links and could delete files outside `.tmp`. GitHub cancelled
the macOS check once.
Protocol change: a spec that deletes files names what must stay, and its tests
cover symbolic links.

## #63 and #71 Replace wrong downloads and limit listing requests (2026-12-25)

Stages: tests and implementation by Opus 5.6 in separate agents, orchestrator
Opus 5.6. Final spec 00:49 UTC, tests 01:15, implementation 03:13 (includes an
interruption). PR #79 opened 03:16, fixes 03:31, merged 04:30.
Review rounds: Sol 1 (six findings, three fixed and three rejected);
CodeRabbit skipped. The fixes had no second review, because the plan for this
batch set one round.
Vinicius touches: approved the plan and the split of the open issues between
threads; asked for the merge.
Went well: 15 cases ran by hand against a local HTTP server. The new checks
accept the 22 real ZIPs on the external drive, up to 2.3 GB.
Went wrong: the first version could delete a valid file in two ways, when a
range response held other bytes and when a ZIP comment contained the end
signature. The spec, the tests and the orchestrator missed both, and Sol found
them. A restart of the T3 server stopped the implementer before the commit, so
the orchestrator reviewed, checked and committed its code.
Protocol change: a spec that deletes files also lists valid files that look
wrong, and its tests show that they stay. Adopted on 2026-12-28.

## #64, #66, #67 and #68 Fix the label helpers (2026-12-25)

Stages: same models. Final spec 00:47 UTC, tests 00:55, implementation 01:02.
PR #77 opened 01:05, fixes 03:14, merged 04:42.
Review rounds: Sol 1 (three findings, two fixed and one rejected); CodeRabbit
skipped. Sol did not review the fixes.
Vinicius touches: approved the plan and the split; decided to pad only `pais`
codes of one or two digits other than zero; asked for the merge.
Went well: a query of the real data before the spec found about 72 million
empty `pais` values, which simple padding would have labeled `COLIS POSTAUX`.
On the real build of `2026-11`, the 74,373,417 rows stayed the same and 505
more rows got a country label.
Went wrong: the spec and the tests missed a numeric `pais`, which repeated
rows, and lookup text in braces, which `cli` ran as R code. Sol found both.
Protocol change: none.

## #65 Read the exact local path in queries (2026-12-25)

Stages: same models. Final spec 01:00 UTC, tests 01:07, implementation 01:11.
PR #78 opened 01:14, fixes 03:18 and 03:26, merged 04:42.
Review rounds: Sol 1 (four findings, three fixed and one rejected); CodeRabbit
skipped. The fixes change more than 20 lines and had no second review, because
the plan set one round.
Vinicius touches: chose to start after the merge of PR #75; asked for an issue
about the same problem in `R/build.R` (#80); asked for the merge.
Went well: tests of duckdb 1.4.0, 1.5.6 and 2.0.1 before the spec settled the
design. The row counts of the 7 tables of the real build match the manifest.
Went wrong: the spec missed links inside a build, folders that the user cannot
list and wildcards in the first folder of a path. One test of links checked
nothing on Windows, and its first fix failed there. GitHub cancelled the macOS
check once.
Protocol change: none.

## #70, #72, #80 and #85 Fix how the build reads CSV and Parquet (2026-12-28)

Stages: same models. For #70, #72 and #80 (2026-12-25): final spec 04:34 UTC,
tests 04:39 and 04:49, implementation 04:42 and 04:52, PR #82 opened 04:56,
review 06:23. For #85, added to the same PR: spec 17:56, tests 18:00,
implementation 18:02, review 18:17. Month build from 18:18 to 20:06, merged
2026-12-28 04:36.
Review rounds: Fable 5.2 (high) on the first three issues (one minor finding,
listed under Tradeoffs in the PR); Sol on #85 (no P0 or P1); CodeRabbit
skipped. The code did not change after the reviews.
Vinicius touches: replaced Sol with Fable when Sol did not start; asked for
issues #85 and #86; asked for the fix of #85 in the same PR and for the month
build; asked for the merge.
Went well: the agent that wrote the tests for #80 found #85, the most serious
bug of the batch, which stored wrong values and dropped rows without an error.
The month build of `2026-11` passed with 37 files and 225,449,810 rows.
Went wrong: the Sol task waited about an hour without starting. The spec of
#80 described the effect of a folder named `codigo=9` as only a false warning,
but the conversion had stored wrong values. PR #78 had fixed the same folder
names in queries, and nobody checked the other reads.
Protocol change: a fix to a DuckDB option or to path handling checks every
DuckDB read in the package in the same issue. Adopted on 2026-12-28.

## #92 Check on R-devel and the previous R release (2027-01-01)

Stages: Opus 5.6 wrote the workflow; no test stage. Spec 2026-12-31 21:06 UTC,
PR #96 opened 21:06, merged 2027-01-01 01:08.
Review rounds: Fable 5.2 (no P0 or P1), because Sol was out of usage.
Vinicius touches: approved the issue and asked for the merge.
Went well: the new jobs check the PDF and HTML manuals, and the macOS run on
demand passed.
Went wrong: the PR first said that R-devel would get binary packages. duckdb
compiles there, so a run without a cache takes about 70 minutes. With the cache
it takes about 4.
Protocol change: none.

## #91 List and clear the cache (2027-01-01)

Stages: Opus 5.6 wrote the tests and the code, and Sonnet 5.6 checked the first
version. Spec 2026-12-31 21:06 UTC, tests 21:10, implementation 21:22, PR #98
opened 21:50, last fix 22:44, merged 2027-01-01 01:08.
Review rounds: Sonnet 5.6 once; Fable 5.2 once, with two P1 findings, both fixed.
Vinicius touches: approved the issue and asked for the merge.
Went well: the review found that `what = "zip"` could delete ZIPs that a stopped
build still needed.
Went wrong: two tests failed only on Windows, where filelock keeps its file open
after a refused lock.
Protocol change: none.

## #90 Bundle an example month and add cnpj_example() (2027-01-01)

Stages: same models. Spec 2026-12-31 21:06 UTC, tests 21:10, implementation
22:03, PR #99 opened 22:29, last sample 2027-01-01 00:51, merged 04:38 with a
squash, so that earlier samples stay out of `main`.
Review rounds: Fable 5.2 compared the sample with the full files (round 1) and
reviewed PR #99 (one P1); Sonnet 5.6 tested the installed package.
Vinicius touches: approved the privacy rules and the download; kept `bairro` and
the list of excluded companies; approved the rows; asked for the merge.
Went well: comparing the sample with the real partner names found initials that
a reading of the company names had missed.
Went wrong: each privacy rule based on the partner files missed former owners.
The final rule allows only known short words in the names of private companies.
A usage limit stopped the implementer once.
Protocol change: none.

## #93, #100 and #101 Run the examples and fix two bugs (2027-01-01)

Stages: Opus 5.6 for all three. The orchestrator fixed #100 and #101, tests
first. Specs 04:38 UTC, PR #102 opened 04:41, PR #103 opened 04:51, both merged
06:00.
Review rounds: Sol on PR #102 (three P1 findings on the tests and the PR text,
all fixed); skipped on PR #103, which changes only documentation.
Vinicius touches: asked for the user test and for the merges.
Went well: Sonnet 5.6 tested `main` as a new user and found #104 and #105. Reading
the output of each example showed that the vignette was wrong about exact copies.
Went wrong: a new test used the same path for `dir` and for the option, so it
could not tell them apart. Sol found it.
Protocol change: none.

## #104 and #105 Company tax tables and secondary CNAE labels (2027-01-01)

Stages: Opus 5.6 wrote the specs, the tests and the code. Specs 06:46 UTC, PRs
#107 and #108 opened 06:50, last fixes 07:18 and 07:22, both merged 15:33.
Review rounds: Sonnet 5.6 tested both branches together as a user; Sol reviewed
each PR once. Sol had five P1 findings: four fixed, and one moved to #109 because
`main` already behaved that way.
Vinicius touches: asked for the plan, the merges and #109.
Went well: the user test led to a clearer warning about damaged files.
Went wrong: the first version of that warning named a tax table that was
connected, and a label test could not notice lost rows. Sol found both.
Protocol change: none.
