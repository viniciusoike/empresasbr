# List secondary CNAEs as a long table

Splits the comma-separated `cnae_fiscal_secundaria` column into one row
per establishment and secondary CNAE. Establishments without secondary
CNAEs do not appear in the result.

## Usage

``` r
cnpj_cnaes_secundarias(x)
```

## Arguments

- x:

  A lazy table of `estabelecimentos` from
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_tbl.md)
  or
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md).
  Filter it first to split only the rows you need.

## Value

A lazy table with the columns `cnpj_basico`, `cnpj_ordem`, `cnpj_dv` and
`cnae_secundaria`.

## Examples

``` r
if (FALSE) { # interactive()
query <- cnpj_tbl("estabelecimentos")
query |>
  dplyr::filter(uf == "AC") |>
  cnpj_cnaes_secundarias() |>
  dplyr::count(cnae_secundaria, sort = TRUE) |>
  dplyr::collect()
DBI::dbDisconnect(dbplyr::remote_con(query))
}
```
