# Connect to built CNPJ Parquet files

Opens a DuckDB connection with one view per complete table in the
selected month's manifest. Views read the Parquet files when queried;
they do not copy data into DuckDB. A local build needs only its
`parquet` directory and manifest, not the source ZIP files. For remote
data, `base_url` points to a directory containing
`<month>/parquet/manifest.csv` and the paths listed in it.

## Usage

``` r
cnpj_connect(month = "latest", dir = NULL, base_url = NULL, ecf = NULL)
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

- ecf:

  ECF snapshot to open with the month, in `YYYY-MM` format. For local
  builds, `NULL` opens the most recent snapshot if there is one, and
  `"latest"` stops if there is none. For remote builds, `NULL` opens no
  snapshot, and `"latest"` is not accepted.

## Value

A DuckDB DBI connection with views for the complete tables in the
manifest of the month and in the manifest of the ECF snapshot.

## Details

Keep the connection open while using lazy tables, then call
[`DBI::dbDisconnect()`](https://dbi.r-dbi.org/reference/dbDisconnect.html)
when finished. Remote reads use DuckDB's `httpfs` extension and require
an HTTP server that supports byte-range requests.

## Incomplete tables

A table is incomplete if its build stopped before the last file. The
connection leaves out incomplete tables, and a warning names them. For a
local build, the warning also gives the
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
call that finishes them. The function stops if no table is complete.
Builds made before the manifest had the `table_complete` column open
without this check.

## ECF snapshots

`regime_tributario` and `imunes_isentas` are not monthly.
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
writes them to `<dir>/ecf/<YYYY-MM>/parquet/`, where `<YYYY-MM>` is the
snapshot described in
[`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md).
The `ecf` argument selects the snapshot to open next to the month. A
snapshot can hold one of the tables or both. A published build has the
same layout, with the snapshot in `<base_url>/ecf/<YYYY-MM>/parquet/`.

## Examples

``` r
if (FALSE) { # interactive()
con <- cnpj_connect()
dplyr::tbl(con, "empresas")
DBI::dbDisconnect(con)
}
```
