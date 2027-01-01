# empresasbr — roadmap

An R package that downloads the Receita Federal open CNPJ data, converts
it to Parquet with DuckDB, and exposes it as lazy dplyr tables. A
monthly pipeline also publishes the Parquet files so users can query
them without running the build themselves.

## Scope

The package covers the Brazilian firm registry and the Receita Federal
datasets keyed by CNPJ that are listed below.

- The CNPJ registry: the nine tables of each monthly release.
- Simples Nacional and MEI status (`Simples.zip`, in each monthly
  release).
- Tax regime: lucro real, lucro presumido, lucro arbitrado, and immune
  or exempt entities, from the ECF files.

Other Receita Federal and Fazenda datasets, such as CNO, CAFIR, PGFN
debt and tax collection, are out of scope. CNO is served by
`realestatebr`.

Reference implementation in Python:
<https://github.com/msperlin/fetch-rf-data>

## Design principles

- Two data layers. The **faithful layer** (silver) is the published
  Parquet. It keeps the source columns and fixes only objective defects:
  fixes that are mechanical, have one correct answer, and are counted in
  the manifest. The **derived layer** (gold) adds conveniences through
  package functions and never modifies the faithful files. Raw source
  files (bronze) are not mirrored; the manifest records their names,
  sizes and checksums.
- Objective defects include encoding, types, sentinel dates, decimal
  commas and NUL bytes. They also include exact duplicate rows in any
  table, and blank rows that duplicate a key held by a complete row. The
  build drops both kinds of row and records the counts.
- Key duplicates with conflicting values are not objective defects. The
  build keeps every row, reports the keys and exposes them through a
  helper; it never picks a winner.
- Identifiers (`cnpj_basico`, `cnpj_ordem`, `cnpj_dv`, CEP, codes) stay
  as character.
- Free-text fields (phone, email, names) are not cleaned.
- All source configuration (base URL, share token, file names, layouts)
  lives in one place, because the RFB changes it periodically.
- Tests come before implementation. Network calls are mocked; real-data
  runs are manual or in CI only.

## Phase 0 — Spike (de-risk the source)

Goal: confirm the riskiest assumptions before designing the API.

List monthly folders from R with `httr2::req_method("PROPFIND")`,
retrying until a valid 207 response.

Download one large file (e.g. `Estabelecimentos0.zip`) with
[`curl::multi_download()`](https://rdrr.io/pkg/curl/man/multi_download.html)
and confirm resume works.

Convert it to Parquet with DuckDB and solve the latin1 / 0x80–0x9F
control-byte problem.

Measure: zip size, CSV size, Parquet size (zstd), conversion time, peak
disk use.

Test the download from a GitHub Actions runner (non-Brazilian IP).

Done when: one table converts cleanly and we know the per-month Parquet
size and whether CI can reach the source.

One large shard has converted locally. The monthly Parquet size is
projected from that shard, not measured from a full build. GitHub
runners downloaded and converted the shard, but the source also
intermittently returned empty HTTP 200 responses. See [source spike
notes](https://viniciusoike.github.io/empresasbr/dev/docs/phase-0.md).

## Phase 1 — Package skeleton and schemas

Create the package (`usethis`), set up testthat, AIR, GitHub Actions for
`R CMD check`.

Encode the layout of the nine tables (column names, types, cleaning
rules) as package data, based on the RFB layout PDF.

Build small CSV fixtures that reproduce known problems: bad encoding,
`0`/`00000000` dates, decimal comma, leading zeros, embedded quotes.

Done when: the schemas are tested against the fixtures.

Implemented and verified locally. See [source spike
notes](https://viniciusoike.github.io/empresasbr/dev/docs/phase-0.md)
for provenance, measurements and remaining Phase 0 evidence.

## Phase 2 — Download layer

[`cnpj_months()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_months.md):
list available months.

`cnpj_files(month)`: list files with sizes.

`cnpj_download(month = "latest", tables, dir = NULL)`: parallel
download, resume, retry, size check against the listing.

Cache under
[`tools::R_user_dir()`](https://rdrr.io/r/tools/userdir.html) by
default, organized by month; the `empresasbr.cache_dir` option overrides
it.

`cli` progress and messages.

Done when: a full month downloads, and an interrupted download resumes.

Verified on 2026-10-12. The `2026-09` month (36 files, 7.45 GB)
downloaded in 44 minutes and every archive passed `unzip -t`. The source
failed often: the first call ended with 17 incomplete files, four reruns
failed at the listing, and the sixth call resumed and finished. A
separately interrupted `Empresas1.zip` resumed from 47.7 MB to the
listed size.

## Phase 3 — Build layer (faithful Parquet)

`cnpj_build(month, tables)`: zip → CSV → Parquet, one file at a time,
deleting intermediates as it goes.

Apply the encoding fix and the type rules from Phase 1.

Validation checks: row counts per file, `cnpj_basico` uniqueness in
`empresas`, share of invalid dates. Report with `cli`, write a manifest
(month, files, rows, checksums).

Keep one Parquet file per source ZIP.

Drop exact duplicate rows and blank rows that duplicate a key, and
record the counts per file in the manifest.

Report key duplicates with conflicting values and add a helper that
returns them:
[`cnpj_duplicates()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_duplicates.md).

Done when: a full month builds within the disk budget and passes the
validation checks.

Verified on 2026-10-12 with `2026-09`. The build converted 36 archives
(7.45 GB) into 5.45 GB of Parquet and 171,800,239 rows in 9 minutes. The
month directory peaked at 16.9 GB, including the ZIPs that the build
keeps. The largest shard, `Estabelecimentos0.zip`, holds a 7.1 GB CSV.
The source has no invalid dates. It has five NUL bytes used as padding
in `estabelecimentos`, which the build drops and counts. `empresas` has
one duplicated `cnpj_basico` (`08314885`, a complete row and a blank row
in `Empresas2.zip`); the build keeps both and warns.

The runner disk budget is met by the runner setup, not by the build. The
`Build CNPJ month` workflow frees preinstalled toolchains before
building and stops if less than 25 GB is free. Deleting each ZIP after
conversion would not fit the build into the default 14 GB, because the
largest shard alone needs about 11 GB: `Estabelecimentos0.zip` (2.24 GB)
holds a 7.15 GB CSV that the build transcodes to a temporary file before
writing 1.57 GB of Parquet. A rebuild of `2026-09` with deduplication on
2026-10-17 peaked at 16.4 GB, starting from 7.3 GB of ZIPs, and took 11
minutes.

The workflow met the budget on a hosted runner on 2026-10-17
([run](https://github.com/viniciusoike/empresasbr/actions/runs/39073968664)).
Freeing disk took under 3 minutes and left about 41.5 GB available. The
`2026-10` month (7.50 GB of ZIPs) downloaded in one call in 68 minutes
and built in 22 minutes into 5.48 GB of Parquet and 172,829,893 rows,
after dropping 293 exact duplicates and 1 blank row. Disk use rose by
17.4 GB at the peak, which left 24.1 GB free.

Deduplication was verified on 2026-10-17 with the `2026-09` `empresas`
files. The build dropped the blank `08314885` row from `Empresas2.zip`
and kept the complete one, leaving 70,085,591 rows and no duplicated
`cnpj_basico`. A row is blank when every non-key column is empty, zero
or `NULL`; that row held `0000`, `00` and empty strings. Duplicates are
resolved within each source file, matching the one-Parquet-per-ZIP
layout. `estabelecimentos` and the lookup tables had no duplicated keys,
and the key check added no measurable time to `Estabelecimentos1.zip`
(23.6 seconds). `socios` has no key, so only exact copies are dropped:
292 rows in 120 groups, all within single files and mostly partner
companies, leaving 28,340,800 rows.

The build keeps one Parquet file per source ZIP, including for
`estabelecimentos`. This layout was verified on a full month, preserves
a direct file-to-archive mapping in the manifest, and avoids a second
build layout before the query layer is implemented. Revisit UF
partitioning if Phase 4 query measurements show a material benefit.

## Phase 4 — Query layer

[`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md):
DuckDB connection over local or remote Parquet.

`cnpj_tbl(table, month = "latest")`: lazy
[`dplyr::tbl()`](https://dplyr.tidyverse.org/reference/tbl.html).

Remote source support via HTTP(S) and DuckDB `httpfs`, so users can
query without downloading a full month.

Done when: typical filters (by UF, CNAE, situação cadastral) run from
both local and remote sources.

Verified on local fixtures and a temporary HTTP server with filters on
`uf`, `cnae_fiscal` and `situacao_cadastral`. Remote reads use an
explicit month and the published manifest; selecting a permanent host
remains Phase 6.

## Phase 5 — Derived layer

Full 14-digit CNPJ column:
[`cnpj_add_cnpj()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_cnpj.md).

RFB (TOM/SIAFI) to IBGE municipality crosswalk:
[`cnpj_add_ibge()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_ibge.md).

Lookup labels (CNAE, natureza jurídica, motivo, país, qualificação):
[`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md).

Secondary CNAEs as a long table:
[`cnpj_cnaes_secundarias()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cnaes_secundarias.md).

[`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_estabelecimentos_full.md):
`estabelecimentos` joined with `empresas` and lookups.

Done when: each helper is tested on fixtures and documented.

Verified on fixtures and on the `2026-09` build on 2026-10-16. The
helpers work on lazy tables, so DuckDB runs the joins and nothing is
copied into R. The crosswalk comes from the Tesouro Nacional SIAFI
municipality list (`tools/municipios_ibge.R`), plus Boa Esperança do
Norte (MT, `5101837`), which the list lacks. It maps every RFB
municipality code in `2026-09` except `9707` (EXTERIOR, 173,012
establishments), which has no IBGE code. Every establishment matched a
company. The joined table has 51 more rows than `estabelecimentos`
because of the duplicated `cnpj_basico` `08314885` in `empresas`. A
count over the full joined month took about 7 seconds locally.
Fixed-code labels cover `situacao_cadastral`, `matriz_filial` and
`porte_empresa`; codes absent from a lookup table get `NA`.

## Phase 6 — Simples Nacional and tax regime

Both sources sit on the same WebDAV share and token as the CNPJ
registry. See [Simples and ECF spike
notes](https://viniciusoike.github.io/empresasbr/dev/docs/phase-6.md).

Simples Nacional and MEI: add `Simples.zip` from each monthly folder as
a tenth table. Encode its layout, build fixtures and include it in
[`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md),
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
and
[`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_tbl.md).

Tax regime: download, build and query
`Dados/Obrigacoes_Acessorias/ECF/entidades-*.zip`. These files are not
monthly; check whether they hold one row per CNPJ and year. Encode the
layouts from `entidades-regime-tributario-dicionarios/`.

Derived helpers that add Simples/MEI status and the tax regime to
`estabelecimentos` or `empresas`.

Move source paths and file patterns into one configuration that covers
all three sources.

Done when: both sources build from a full download, pass validation
checks, and join to `empresas` by `cnpj_basico`.

## Phase 7 — Distribution

Choose a host and set it up.

Monthly GitHub Actions workflow: detect new month, build, validate,
upload, update manifest.

Retention policy (how many past months to keep).

Failure alerts when the source layout changes.

Done when: a new month publishes without manual steps.

## Phase 8 — Documentation and release

README with installation and a minimal example.

Vignettes: getting started, data dictionary, municipal analysis with
IBGE codes.

pkgdown site.

Publish 0.1.0 on r-universe; submit 0.2.0 to CRAN.

## Open decisions

- **Release order (decided 2026-12-07).** Release 0.1.0 covers the CNPJ
  registry (phases 0 to 5 and the phase 8 docs) and ships on r-universe.
  Release 0.2.0 adds phase 6 and goes to CRAN. Release 0.3.0 adds phase
  7; it was part of 0.2.0 until 2026-12-31.

- **Host and history (decided 2026-10-18).** Cloudflare R2 Standard on a
  custom domain, with the latest three months public and older completed
  builds archived privately in OneDrive. Implementation and endpoint
  validation remain pending. See [storage and
  retention](https://viniciusoike.github.io/empresasbr/dev/docs/storage-and-retention.md).

- **`socios` and LGPD.** Mirror as published, with no enrichment.

## Risks

- RFB changes the URL, share token, or file layout (last change: January
  2026).
- CI runners may lack disk space (~14 GB guaranteed) or be blocked by
  the source. A month build peaks at about 16.4 GB, so the workflow
  depends on freeing preinstalled toolchains; a change to GitHub’s
  runner image could shrink that margin.
- Data bugs that only appear on the full dataset.
