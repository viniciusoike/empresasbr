# Add the 14-digit CNPJ

Adds a `cnpj` column that concatenates `cnpj_basico`, `cnpj_ordem` and
`cnpj_dv`, placed after `cnpj_dv`. The column is character and keeps the
leading zeros. It is `NA` if any of the three parts is `NA`.

## Usage

``` r
cnpj_add_cnpj(x)
```

## Arguments

- x:

  A lazy table from
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_tbl.md)
  or
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md)
  with the columns `cnpj_basico`, `cnpj_ordem` and `cnpj_dv`.

## Value

A lazy table with the added column.

## Details

The function stops if `x` already has a `cnpj` column.

## Examples

``` r
query <- cnpj_tbl("estabelecimentos", dir = cnpj_example())
query |>
  cnpj_add_cnpj() |>
  dplyr::select(cnpj_basico, cnpj_ordem, cnpj_dv, cnpj) |>
  utils::head(5) |>
  dplyr::collect()
#> # A tibble: 5 × 4
#>   cnpj_basico cnpj_ordem cnpj_dv cnpj          
#>   <chr>       <chr>      <chr>   <chr>         
#> 1 03918382    0001       25      03918382000125
#> 2 07924929    0001       56      07924929000156
#> 3 10177053    0001       36      10177053000136
#> 4 11288182    0002       45      11288182000245
#> 5 14850852    0006       97      14850852000697
DBI::dbDisconnect(dbplyr::remote_con(query))
```
