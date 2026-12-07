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
