# Query a CNPJ table lazily

Returns a lazy `dplyr` table over the selected month's Parquet files.
Use `dplyr` verbs to filter or select columns, then
[`dplyr::collect()`](https://dplyr.tidyverse.org/reference/compute.html)
to read the result. To query several tables on one connection, call
[`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md)
and then `dplyr::tbl(con, "table")` for each table. Disconnect that
connection after collecting the results. The table returned by
`cnpj_tbl()` holds its own connection open. Disconnect it after
collecting the results with
`DBI::dbDisconnect(dbplyr::remote_con(query))`. That connection also
holds the month's lookup tables, which
[`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md)
uses.

## Usage

``` r
cnpj_tbl(table, month = "latest", dir = NULL, base_url = NULL)
```

## Arguments

- table:

  One CNPJ table name. See
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
  for the table names.

- month:

  A month in `YYYY-MM` format, or an ECF snapshot for
  `regime_tributario` and `imunes_isentas`. `"latest"` selects the most
  recent local build of the table's source. Remote reads require an
  explicit value.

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

## Value

A lazy `tbl_sql`.

## Details

The function stops if the build of `table` did not finish. For a local
build, the error gives the
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
call that finishes it. `"latest"` does not fall back to an older month.
If a lookup table is incomplete, the connection leaves it out.

## Examples

``` r
# `cnpj_example()` is a small sample. Leave out `dir` to read your own build.
query <- cnpj_tbl("estabelecimentos", dir = cnpj_example())
query |>
  dplyr::filter(uf == "SP", nome_fantasia != "") |>
  dplyr::select(cnpj_basico, nome_fantasia, cnae_fiscal) |>
  utils::head(5) |>
  dplyr::collect()
#> # A tibble: 5 × 3
#>   cnpj_basico nome_fantasia                        cnae_fiscal
#>   <chr>       <chr>                                <chr>      
#> 1 48074817    HUB                                  7490104    
#> 2 60591607    PRIME FOODS ALIMENTOS                4712100    
#> 3 57813917    GABINETE DO SECRETARIO E ASSESSORIAS 8411600    
#> 4 01409713    GO GOV GABINETE DO SECRETARIO        8411600    
#> 5 29654067    MEGA ADMINISTRADORA                  6550200    
DBI::dbDisconnect(dbplyr::remote_con(query))
```
