# Download a month of CNPJ data

Downloads the ZIP files of one month in parallel. Files already complete
are skipped, and partial files resume where they stopped, so running the
function again continues an interrupted download. A file is complete
when its size matches the source listing.

## Usage

``` r
cnpj_download(month = "latest", tables = NULL, dir = NULL, max_tries = 10L)
```

## Arguments

- month:

  A month in `YYYY-MM` format, or `"latest"` for the most recent
  release. For `regime_tributario` and `imunes_isentas`, `month` is a
  snapshot, and only the current one can be downloaded. Use `"latest"`
  to select them together with monthly tables.

- tables:

  One or more tables to download: `empresas`, `estabelecimentos`,
  `socios`, `cnaes`, `motivos`, `municipios`, `naturezas`, `paises`,
  `qualificacoes`, `simples`, `regime_tributario` or `imunes_isentas`.
  There is no default, because a full month takes several gigabytes.

- dir:

  Root directory for downloads. Files are stored in a subdirectory named
  after the month, or in `ecf/<YYYY-MM>` for an ECF snapshot. `NULL`
  uses the `empresasbr.cache_dir` option or, when the option is unset,
  the user cache directory given by
  [`tools::R_user_dir()`](https://rdrr.io/r/tools/userdir.html).

- max_tries:

  Maximum download attempts per call. Waits between attempts grow from 2
  seconds to 5 minutes.

## Value

Invisibly, a data frame with one row per file of the selected tables. It
has the columns of
[`cnpj_files()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_files.md)
and an extra `path` column. For ECF files, `month` holds the snapshot.

## ECF snapshots

`regime_tributario` and `imunes_isentas` come from the ECF files, which
are not monthly. The source replaces them under the same names and keeps
only the current ones. The package stores them as a snapshot in
`<dir>/ecf/<YYYY-MM>/`, and both tables share the same snapshot. The
label is the month (UTC) in which the source last changed one of its
`entidades-*.zip` files. The folder has the same layout as a month
folder: the ZIP files, `files.csv` with the source listing, and the
`parquet` directory written by
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md).
For these files, `files.csv` also records the last-modified time.

`imunes_isentas` has one row per return of an immune or exempt entity
for one period. `regime_tributario` covers the other tax regimes, with
one row per company, year, SCP and regime in each source file.

When the source has replaced a file since the last download, the
function deletes the local ZIP and downloads the new one from the start.

## Examples

``` r
if (FALSE) { # interactive()
cnpj_download(tables = "cnaes")
}
```
