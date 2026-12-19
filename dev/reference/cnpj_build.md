# Build Parquet files for a month

Converts the downloaded ZIP files of one month to Zstandard Parquet, one
Parquet file per source archive. Each archive is checked with
`unzip -t`, then its CSV is streamed out of the ZIP, converted to UTF-8
in a temporary file and written to Parquet. The temporary file is
deleted before the next archive starts. ZIP files are kept.

## Usage

``` r
cnpj_build(month = "latest", tables = NULL, dir = NULL, overwrite = FALSE)
```

## Arguments

- month:

  A month in `YYYY-MM` format, or `"latest"` for the most recent month
  downloaded to `dir`.

- tables:

  One or more tables to build. See
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
  for the table names.

- dir:

  Root directory used by
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md).
  `NULL` uses the same default as
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md).

- overwrite:

  If `TRUE`, rebuild Parquet files that already exist.

## Value

Invisibly, the manifest rows for the selected tables: a data frame with
the columns `month`, `table`, `source_file`, `source_bytes`,
`parquet_file` (relative to the Parquet directory), `parquet_bytes`,
`rows`, `invalid_dates`, `nul_bytes`, `duplicate_rows`, `blank_rows` and
`md5`.

## Details

The conversion keeps the source columns and values. It fixes only the
encoding, column types, invalid dates (which become `NA`) and decimal
commas, and it drops NUL bytes, which some text fields use as padding.
Identifiers stay as character.

Within each source file, rows that share a key lose two kinds of
duplicate: exact copies, and blank rows when the key also has a complete
row. A row is blank when every column outside the key is empty, zero or
`NA`. Rows with the same key and different values are kept. `socios` has
no key, so only its exact copies are dropped.

Parquet files are written to `<dir>/<month>/parquet/<table>/`, next to a
`manifest.csv` with the source file, row count, number of invalid dates
and NUL bytes, dropped rows, and the MD5 checksum of each Parquet file.
Files already in the manifest are skipped when their size and checksum
match and their source metadata is unchanged. Rebuilds keep the previous
Parquet file until its replacement is ready. After the build, the
function reports rows per table and the share of invalid dates, and
warns about empty files and duplicated keys.
[`cnpj_duplicates()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_duplicates.md)
returns those rows.

## Examples

``` r
if (FALSE) { # interactive()
cnpj_download(tables = "cnaes")
cnpj_build(tables = "cnaes")
}
```
