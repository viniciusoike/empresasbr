# Download a month of CNPJ data

Downloads the ZIP files of one month in parallel. Files already complete
are skipped, and partial files resume where they stopped, so running the
function again continues an interrupted download.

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
  [`cnpj_cache()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cache.md)
  shows what this directory holds.

- max_tries:

  Maximum number of attempts. The limit applies to each request for the
  source listing and to the downloads. Waits between attempts start at 2
  seconds and grow up to 1 minute for the listing and 5 minutes for the
  downloads.

## Value

Invisibly, a data frame with one row per file of the selected tables. It
has the columns of
[`cnpj_files()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_files.md)
and an extra `path` column. For ECF files, `month` holds the snapshot.

## Complete files

The function checks the selected files before it downloads and after
each attempt. A file is complete when it has the size given by the
source listing and its beginning and end belong to the same ZIP. This
check reads only a few bytes.
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
tests the whole file.

The function deletes the following files, says so, and downloads them
from the start.

- Files of any size that are not ZIP files, such as a maintenance page
  of the server.

- Files of the listed size that are damaged ZIP files.

- Files that the source has replaced. For a complete monthly file whose
  modified time differs from the listing, the function compares its last
  bytes with the source. If they are equal, it keeps the file and sets
  the time of the source. If the source does not answer, it keeps the
  file and gives a warning. For the ECF files, a new modified time in
  the listing is enough.

A ZIP file larger than the listed size stops the download with an error.

## Disk space

The nine registry tables of a month take about 7.5 GB of ZIP files and
5.5 GB of Parquet files, and disk use peaks at about 17 GB during the
build. `simples` adds about 0.3 GB of ZIP and 0.2 GB of Parquet files.

The package keeps every month until you delete it.
[`cnpj_cache()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cache.md)
shows the months on disk and their sizes, and
[`cnpj_cache_clear()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cache_clear.md)
deletes them.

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
