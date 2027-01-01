# List secondary CNAEs as a long table

Splits the comma-separated `cnae_fiscal_secundaria` column into one row
per establishment and secondary CNAE. Establishments without secondary
CNAEs do not appear in the result.
[`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md)
adds the label of each code as `cnae_secundaria_descricao`.

## Usage

``` r
cnpj_cnaes_secundarias(x)
```

## Arguments

- x:

  A lazy table of `estabelecimentos` from
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_tbl.md)
  or
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md),
  or the result of
  [`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_estabelecimentos_full.md).
  Filter it first to split only the rows you need.

## Value

A lazy table with the columns `cnpj_basico`, `cnpj_ordem`, `cnpj_dv` and
`cnae_secundaria`.

## Examples

``` r
query <- cnpj_tbl("estabelecimentos", dir = cnpj_example())
query |>
  dplyr::filter(uf == "AC") |>
  cnpj_cnaes_secundarias() |>
  dplyr::count(cnae_secundaria) |>
  cnpj_add_labels() |>
  dplyr::arrange(dplyr::desc(n), cnae_secundaria) |>
  utils::head(5) |>
  dplyr::collect()
#> # A tibble: 5 × 3
#>   cnae_secundaria cnae_secundaria_descricao                                    n
#>   <chr>           <chr>                                                    <dbl>
#> 1 4742300         Comércio varejista de material elétrico                     23
#> 2 4782201         Comércio varejista de calçados                              22
#> 3 4744001         Comércio varejista de ferragens e ferramentas               20
#> 4 4744099         Comércio varejista de materiais de construção em geral      20
#> 5 4930202         Transporte rodoviário de carga, exceto produtos perigos…    16
DBI::dbDisconnect(dbplyr::remote_con(query))
```
