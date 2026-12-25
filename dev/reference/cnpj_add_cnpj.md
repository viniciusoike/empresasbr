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
if (FALSE) { # interactive()
query <- cnpj_tbl("estabelecimentos")
query |>
  cnpj_add_cnpj() |>
  utils::head(10) |>
  dplyr::collect()
DBI::dbDisconnect(dbplyr::remote_con(query))
}
```
