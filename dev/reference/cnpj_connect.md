# Connect to built CNPJ Parquet files

Opens a DuckDB connection with one view per table in the selected
month's manifest. Views read the Parquet files when queried; they do not
copy data into DuckDB. A local build needs only its `parquet` directory
and manifest, not the source ZIP files. For remote data, `base_url`
points to a directory containing `<month>/parquet/manifest.csv` and the
paths listed in it.

## Usage

``` r
cnpj_connect(month = "latest", dir = NULL, base_url = NULL)
```

## Arguments

- month:

  A month in `YYYY-MM` format. `"latest"` selects the most recent
  locally built month; remote reads require an explicit month.

- dir:

  Root directory used by
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md).
  `NULL` uses the same default as
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md).

- base_url:

  Optional HTTP(S) URL of a published build root. When given, `dir` is
  not used.

## Value

A DuckDB DBI connection with views for the tables in the manifest.

## Details

Keep the connection open while using lazy tables, then call
[`DBI::dbDisconnect()`](https://dbi.r-dbi.org/reference/dbDisconnect.html)
when finished. Remote reads use DuckDB's `httpfs` extension and require
an HTTP server that supports byte-range requests.

## Examples

``` r
if (FALSE) { # interactive()
con <- cnpj_connect()
dplyr::tbl(con, "empresas")
DBI::dbDisconnect(con)
}
```
