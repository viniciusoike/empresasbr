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
  A relative path is resolved when the connection is created, so a later
  [`setwd()`](https://rdrr.io/r/base/getwd.html) does not change what
  queries read.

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
when finished. Remote reads require an HTTP server that supports
byte-range requests.

## Remote reads and the httpfs extension

DuckDB, the database engine behind the duckdb package, reads files over
HTTP(S) with an add-on called `httpfs`. The first remote read downloads
it from `extensions.duckdb.org`, a few megabytes, and later reads use
the installed copy. An update of duckdb needs a new download.

The duckdb package chooses where to store the extension. Since version
1.5.5, it uses the directory `~/.duckdb` if it exists. On Windows, this
is `.duckdb` in your user profile folder, such as
`C:/Users/<name>/.duckdb`. Otherwise it uses a temporary directory, and
each R session downloads the extension again. To keep it, create the
directory. The help topic `duckdb_storage` of the duckdb package lists
the other ways to set the location. Versions before 1.5.5 use other
directories.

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
# `cnpj_example()` is a small sample. Leave out `dir` to read your own build.
con <- cnpj_connect(dir = cnpj_example())
DBI::dbListTables(con)
#>  [1] "cnaes"             "empresas"          "estabelecimentos" 
#>  [4] "imunes_isentas"    "motivos"           "municipios"       
#>  [7] "naturezas"         "paises"            "qualificacoes"    
#> [10] "regime_tributario" "simples"           "socios"           
dplyr::tbl(con, "estabelecimentos") |>
  dplyr::count(uf, sort = TRUE) |>
  utils::head(5) |>
  dplyr::collect()
#> # A tibble: 5 × 2
#>   uf        n
#>   <chr> <dbl>
#> 1 SP      265
#> 2 AC      152
#> 3 MG       94
#> 4 RJ       72
#> 5 RS       60
DBI::dbDisconnect(con)
```
