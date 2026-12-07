# Agent backlog

The remaining roadmap (phases 6 to 8), split into issues for the workflow in
[agent-workflow.md](agent-workflow.md). Each entry is a GitHub issue; its
number follows the title. Entries labeled `needs-vinicius` need an account, a
credential, real downloads or a decision, and agents skip them until the
label is removed.

## Releases

Release 0.1.0 covers the CNPJ registry and ships on r-universe: entries 13
to 17, in the `0.1.0` milestone. Release 0.2.0 adds Simples, the ECF tax
regime and public Parquet hosting, then goes to CRAN: entries 3 to 12, in
the `0.2.0` milestone. Decided on 2026-12-07.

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
