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
  release.

- tables:

  One or more tables to download: `empresas`, `estabelecimentos`,
  `socios`, `cnaes`, `motivos`, `municipios`, `naturezas`, `paises`,
  `qualificacoes` or `simples`. There is no default, because a full
  month takes several gigabytes.

- dir:

  Root directory for downloads. Files are stored in a subdirectory named
  after the month. `NULL` uses the `empresasbr.cache_dir` option or,
  when the option is unset, the user cache directory given by
  [`tools::R_user_dir()`](https://rdrr.io/r/tools/userdir.html).

- max_tries:

  Maximum download attempts per call. Waits between attempts grow from 2
  seconds to 5 minutes.

## Value

Invisibly, the data frame returned by
[`cnpj_files()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_files.md)
for the selected tables, with an extra `path` column.

## Examples

``` r
if (FALSE) { # interactive()
cnpj_download(tables = "cnaes")
}
```
