# Rows that share a key

Returns the rows whose key appears more than once in the selected month.
Within each ZIP file,
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
drops exact copies, and blank rows when the key also has a row that is
not blank. It keeps all other rows that share a key and warns about
them. This function shows them.

## Usage

``` r
cnpj_duplicates(table, month = "latest", dir = NULL, base_url = NULL)
```

## Arguments

- table:

  One CNPJ table with a key: any table except `socios`.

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

A lazy `tbl_sql` with the table's columns. Disconnect it after
collecting the results with
`DBI::dbDisconnect(dbplyr::remote_con(query))`.

## Details

Some of these rows have different values, and others can be identical.
The build compares copies as text, after it converts the encoding and
drops NUL bytes, and before it converts dates, numbers and CNAE codes.
Identical rows can therefore remain in two cases.

- Their source text differed. For example, the dates `0`, `00000000` and
  empty in `simples` all become `NA`.

- They come from different ZIP files.

The keys are `cnpj_basico` for `empresas` and `simples`; `cnpj_basico`,
`cnpj_ordem` and `cnpj_dv` for `estabelecimentos`; `ano`, `cnpj` and
`cnpj_da_scp` for `regime_tributario`; `cnpj`, `cod_scp`, `dt_ini` and
`dt_fin` for `imunes_isentas`; and `codigo` for the lookup tables.
`socios` has no key.

## Examples

``` r
# `cnpj_example()` is a small sample. Leave out `dir` to read your own build.
query <- cnpj_duplicates("regime_tributario", dir = cnpj_example())
query |>
  dplyr::filter(ano == 2020) |>
  dplyr::select(ano, cnpj, cnpj_da_scp, forma_de_tributacao) |>
  dplyr::arrange(cnpj, forma_de_tributacao) |>
  dplyr::collect()
#> # A tibble: 9 × 4
#>     ano cnpj               cnpj_da_scp forma_de_tributacao      
#>   <int> <chr>              <chr>       <chr>                    
#> 1  2020 09.556.974/0001-20 0           LUCRO PRESUMIDO          
#> 2  2020 09.556.974/0001-20 0           LUCRO REAL               
#> 3  2020 12.303.140/0001-18 0           LUCRO PRESUMIDO/ARBITRADO
#> 4  2020 12.303.140/0001-18 0           LUCRO PRESUMIDO/ARBITRADO
#> 5  2020 19.631.544/0001-80 0           LUCRO PRESUMIDO          
#> 6  2020 19.631.544/0001-80 0           LUCRO PRESUMIDO/REAL     
#> 7  2020 19.631.544/0001-80 0           LUCRO PRESUMIDO/REAL     
#> 8  2020 23.266.632/0001-05 0           LUCRO PRESUMIDO          
#> 9  2020 23.266.632/0001-05 0           LUCRO REAL               
DBI::dbDisconnect(dbplyr::remote_con(query))
```
