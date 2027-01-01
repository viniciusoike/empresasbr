# Agent backlog

The remaining roadmap (phases 6 to 9), split into issues for the workflow in
[agent-workflow.md](agent-workflow.md). Each entry is a GitHub issue; its
number follows the title. Entries labeled `needs-vinicius` need an account, a
credential, real downloads or a decision, and agents skip them until the
label is removed.

## Releases

Release 0.1.0 covers the CNPJ registry and ships on r-universe: entries 13
to 17, in the `0.1.0` milestone. Release 0.2.0 adds Simples and the ECF tax
regime, then goes to CRAN: entries 3 to 7 and 18 to 25, in the `0.2.0`
milestone. Release 0.3.0 adds public Parquet hosting: entries 8 to 12 and 26, in
the `0.3.0` milestone. Decided on 2026-12-07; hosting moved to 0.3.0 on 2026-12-31.

The spec stage refines each entry against `main` on the day of work, so the
acceptance criteria below are a starting point.

## Phase 6: Simples Nacional and tax regime

### 1. Describe every source in one configuration (#21)

Label: `agent-ready`. Depends on: none.

`cnpj_source` in `R/source.R` describes the nine CNPJ tables of the monthly
folder. Simples sits in the same folder; the ECF files sit under
`Dados/Obrigacoes_Acessorias/ECF/` and are not monthly. Restructure the
configuration so that each source declares its path, whether it is monthly,
its file patterns, encoding and delimiter.

- Acceptance: the CNPJ registry keeps its current behavior, and every
  existing test passes unchanged.
- Acceptance: download, build and query code read paths and patterns only
  from the configuration; no file pattern is hard-coded elsewhere.
- Acceptance: a test checks that each configured source has the required
  fields.
- Out of scope: adding Simples or ECF entries, or any new download.

### 2. Spike: inspect Simples and ECF files (#22)

Label: `needs-vinicius` (real downloads). Depends on: none.

Download `Simples.zip` for one month and one ECF `entidades-*.zip` file.
Record in `docs/phase-6.md` the file names, sizes, encoding, delimiter,
column count, row count, and whether ECF holds one row per CNPJ and year.
Read the layouts in `entidades-regime-tributario-dicionarios/`.

- Acceptance: `docs/phase-6.md` holds the measurements and the commands
  that produced them.
- Acceptance: the notes list the defects found (encoding, sentinels,
  duplicates), so the next issues can build fixtures from them.
- Out of scope: package code.

### 3. Encode the Simples layout and build fixtures (#23)

Label: `agent-ready` after issue 2. Depends on: 1, 2.

- Acceptance: `inst/schema.csv` holds the Simples columns, types and
  cleaning rules, with `cnpj_basico` as character.
- Acceptance: a small fixture ZIP reproduces the defects recorded in
  `docs/phase-6.md`, and schema tests run against it.
- Out of scope: download and build changes.

### 4. Download, build and query Simples (#24)

Label: `agent-ready`. Depends on: 3.

- Acceptance: `cnpj_download()`, `cnpj_build()` and `cnpj_tbl()` accept
  `simples` as a tenth table, with tests on the fixture.
- Acceptance: the manifest records Simples like the other tables.
- Out of scope: derived helpers.

### 5. Encode the ECF layouts and build fixtures (#25)

Label: `agent-ready` after issue 2. Depends on: 1, 2.

- Acceptance: the ECF tables have schema entries and fixtures that
  reproduce the defects recorded in `docs/phase-6.md`.
- Acceptance: the schema states the ECF key (CNPJ and year, or what the
  spike found).
- Out of scope: download and build changes.

### 6. Download, build and query ECF tax regime files (#26)

Label: `agent-ready`. Depends on: 5.

The ECF files are not monthly, so the issue decides how they sit in the
cache and the manifest. The spec stage proposes the layout, and Vinicius
approves it before the tests are written.

- Acceptance: the ECF files download, build and query from fixtures.
- Acceptance: the cache and manifest layout for non-monthly sources is
  documented in the function help.
- Out of scope: derived helpers.

### 7. Add Simples, MEI and tax regime helpers (#27)

Label: `agent-ready`. Depends on: 4, 6.

- Acceptance: derived helpers add Simples/MEI status and tax regime to
  `empresas` or `estabelecimentos` by `cnpj_basico`, on lazy tables.
- Acceptance: tests cover CNPJs absent from Simples or ECF, which get
  `NA`.
- Out of scope: changes to the faithful layer.

## Phase 7: distribution

### 8. Set up R2, the custom domain and credentials (#28)

Label: `needs-vinicius`. Depends on: none.

Create the Cloudflare R2 bucket, the custom domain and API credentials, and
store the credentials as GitHub secrets. See
[storage-and-retention.md](storage-and-retention.md).

### 9. Upload a built month to an S3-compatible host (#29)

Label: `agent-ready`. Depends on: 4, 6.

- Acceptance: an upload step sends the Parquet files and manifest of one
  month, then checks sizes and checksums on the host.
- Acceptance: tests run against a mocked endpoint; credentials come only
  from environment variables.
- Out of scope: running it against R2.

### 10. Monthly publication workflow (#30)

Label: `agent-ready`, first run by Vinicius. Depends on: 8, 9.

- Acceptance: a GitHub Actions workflow detects a new source month, builds,
  validates, uploads and updates the manifest.
- Acceptance: a failed step leaves the previous public month untouched.
- Out of scope: retention.

### 11. Retention of public months (#31)

Label: `needs-vinicius` (where the OneDrive archive runs). Depends on: 10.

- Acceptance: public months beyond the latest three are removed only after
  the archive of that month is verified.
- Acceptance: the manifest records which snapshots remain available.

### 12. Alert when the source layout changes (#32)

Label: `agent-ready`. Depends on: 10.

- Acceptance: the monthly workflow compares the source listing and CSV
  headers with the configuration, and opens a GitHub issue when they
  differ.
- Acceptance: the check runs before the build, so a layout change does not
  publish a broken month.

## Phase 8: documentation and release

### 13. README with installation and a minimal example (#33)

Label: `agent-ready`. Depends on: none.

The README documents the CNPJ registry only. A public host for remote
queries arrives in 0.2.0.

### 14. Vignettes (#34)

Label: `agent-ready`. Depends on: none. Visual review by Sonnet 5.5.

Three vignettes for the CNPJ registry: getting started, data dictionary
(generated from `inst/schema.csv`), and municipal analysis with IBGE codes.
The vignettes must build without network access. The municipal analysis
reads a small aggregate that a `data-raw/` script produces from a local
month build. Agents write and test the script on fixtures; Vinicius runs it
against the `2026-09` build on the T7 drive.

### 15. pkgdown site (#35)

Label: `agent-ready`. Depends on: 13, 14. Visual review by Sonnet 5.5.

The repo's `docs/` already holds project notes, so the site builds to
another destination and deploys from GitHub Actions.

### 16. Publish 0.1.0 on r-universe (#36)

Label: `needs-vinicius`. Depends on: 17.

Decided on 2026-12-07: r-universe for 0.1.0, CRAN with 0.2.0. Vinicius tags
`v0.1.0`, creates the GitHub release and registers the package on
r-universe.

### 17. Prepare the 0.1.0 release (#39)

Label: `agent-ready`. Depends on: 13, 14, 15.

- Acceptance: version `0.1.0` in `DESCRIPTION` and as the `NEWS.md`
  heading; the README no longer calls the package early development.
- Acceptance: `urlchecker::url_check()` is clean, and
  `devtools::check(cran = TRUE)` returns 0 errors and 0 warnings.
- Out of scope: the tag, the GitHub release and r-universe.

## Phase 9: first CRAN release

Approved on 2026-12-31 for the `0.2.0` milestone.

| Wave | Entries | Starts when |
|---|---|---|
| 1 | 18, 20, 22, in parallel | Vinicius approves the entries |
| 2 | 19 | 18 is merged |
| 3 | 21 | 19, 20 and 22 are merged |
| 4 | 23 | 21 is merged |

### 18. Bundle an example month and add `cnpj_example()` (#90)

Label: `agent-ready`. Depends on: none. Vinicius approved the privacy rules and
the download on 2026-12-31, and reviews the rows before the merge.

`cnpj_example()` returns the path of a small built month and ECF snapshot
inside the package. Every query function already takes `dir`, so
`cnpj_tbl("empresas", dir = cnpj_example())` works offline. The helper follows
`readxl::readxl_example()` and the *R Packages* book (section 7.3.2).

- Acceptance: the example has the twelve tables, a manifest for the month and
  one for the ECF snapshot, and the source ZIP of `motivos` with its
  `files.csv`, so that `cnpj_build()` can run on a copy.
- Acceptance: `cnpj_connect()`, `cnpj_tbl()`, `cnpj_duplicates()`,
  `cnpj_estabelecimentos_full()` and each `cnpj_add_*()` helper return rows
  from it, with both matched and `NA` values for Simples and tax regime.
- Acceptance: `data-raw/example-data.R` filters the real files, writes small
  ZIPs and builds them with `cnpj_build()`, so the example has the real layout.
- Acceptance: the sample follows the privacy rules below, and a test checks
  them on the bundled files.
- Acceptance: the example is under 1 MB, and no path in the tarball is longer
  than 100 characters. The files go in `inst/example/`, because the ECF paths
  reach 103 characters under `inst/extdata/example/`.
- Acceptance: no function writes to the installed directory.
- Out of scope: changes to the help pages of other functions (19).

Privacy rules, since a CRAN release stays in the archive for good:

- Leave out individual entrepreneurs, MEIs and natural persons, whose company
  name is often a person's name.
- Leave out companies whose name shares a word with the name of a partner.
- Blank email, phones, fax, street, number and complement.
- Replace the names and documents in `socios` with invented ones.
- State in `?cnpj_example` that the rows are a filtered and edited sample, not
  for analysis.

The script needs `Empresas*.zip` (1.4 GB) and `Socios*.zip` (0.7 GB) of
`2026-11` on the T7 drive. The other files are already there.

### 19. Run the examples of the help pages (#93)

Label: `agent-ready`. Depends on: 18.

- Acceptance: the examples of the eleven functions that build, query or derive
  run without a condition, on `cnpj_example()`.
- Acceptance: `cnpj_months()`, `cnpj_files()` and `cnpj_download()` keep
  `@examplesIf interactive()`, because the source often fails and an example
  must not.
- Acceptance: the `cnpj_build()` example copies the ZIP to a temporary
  directory and deletes it at the end.
- Acceptance: the query chunks of the "Get started" vignette run and show their
  output.
- Acceptance: each example takes under 5 seconds in `R CMD check --as-cran`,
  and none leaves files behind.
- Out of scope: the municipal vignette, which keeps its own aggregate.

### 20. List and clear the cache (#91)

Label: `agent-ready`. Depends on: none.

CRAN allows files in `tools::R_user_dir()` if the package manages them actively
and keeps them small. Add `cnpj_cache()` and `cnpj_cache_clear()`, modelled on
`metrosp_cache()` and `metrosp_cache_clear()`, which are on CRAN.

- Acceptance: `cnpj_cache()` returns one row per month and ECF snapshot, with
  the size of its ZIPs and of its Parquet files, and prints the directory.
- Acceptance: `cnpj_cache_clear()` deletes one month or snapshot, or only its
  ZIPs, which queries do not need. Deleting everything takes an explicit
  `"all"`; a call without arguments stops.
- Acceptance: it deletes only what the package wrote. Tests show that unrelated
  files, other folders and the targets of symbolic links stay.
- Acceptance: it stops if a build holds the lock of the month.
- Acceptance: `?cnpj_download` gives the size of a month and links to both
  functions.
- Out of scope: automatic deletion. `metrosp` deletes data unused for 90 days,
  but a month here takes more than an hour to download again.

### 21. Prepare the 0.2.0 release (#94)

Label: `agent-ready`. Depends on: 19, 20, 22, 24, 25.

- Acceptance: `DESCRIPTION` has version `0.2.0`, explains CNPJ, names Simples
  Nacional and the ECF tax regime, and asks for R 4.2.0, which current duckdb
  releases need.
- Acceptance: the README no longer promises a public host in 0.2.0, shows
  `cnpj_example()` and says how to install from CRAN.
- Acceptance: `NEWS.md` has a `0.2.0` heading, and the fixes that can change
  results come first.
- Acceptance: `cran-comments.md` explains the note, the URLs that block
  automated requests, the cache and the three conditional examples. It and
  `CRAN-SUBMISSION` are in `.Rbuildignore`.
- Acceptance: `inst/WORDLIST` leaves the spell check clean.
- Out of scope: the submission and the tag (23).

### 22. Check on R-devel and the previous R release (#92)

Label: `agent-ready`. Depends on: none.

CI checks only the release version of R, and r-universe checks only the
released 0.1.0.

- Acceptance: pull requests also check Ubuntu with R-devel and with the
  previous R release.
- Acceptance: one job runs `R CMD check --as-cran` with the PDF manual.
- Out of scope: the macOS schedule.

### 23. Submit 0.2.0 to CRAN (#95)

Label: `needs-vinicius`. Depends on: 21.

- Run the on-demand macOS check, win-builder with R-devel and
  `build-month.yaml` for the latest month on the release commit.
- Submit with `devtools::submit_cran()` and confirm by email.
- After acceptance, tag `v0.2.0`, create the GitHub release and check that
  r-universe serves it.

### 24. Simples and tax regime on `cnpj_estabelecimentos_full()` (#104)

Label: `agent-ready`. Depends on: none.

- Acceptance: `cnpj_add_simples()` and `cnpj_add_regime()` work on the result of
  `cnpj_estabelecimentos_full()` when their tables are built.
- Acceptance: `cnpj_estabelecimentos_full()` still works without these tables,
  and its columns and rows do not change.
- Out of scope: adding the Simples or regime columns by default.

### 25. Label secondary CNAEs (#105)

Label: `agent-ready`. Depends on: none.

- Acceptance: `cnpj_add_labels()` adds `cnae_secundaria_descricao` to the result
  of `cnpj_cnaes_secundarias()`, without changing the number of rows.
- Out of scope: labels inside `cnae_fiscal_secundaria`.

### 26. Stop only the queries that need a missing Parquet file (#109)

Label: none yet. Depends on: none. For after 0.2.0.

- Acceptance: `cnpj_tbl()` stops only if a file of a table that it needs is
  missing, and the error names the table and suggests `cnpj_build()`.
- Acceptance: the spec decides what `cnpj_connect()` and
  `cnpj_estabelecimentos_full()` do with tables that they can leave out.
- Out of scope: remote reads, which do not check that the files exist.
