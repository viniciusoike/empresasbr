# Add IBGE municipality codes

Adds a `municipio_ibge` column with the 7-digit IBGE code of the RFB
municipality code in `municipio`, placed after `municipio`. Codes
without an IBGE equivalent, such as `9707` (abroad), get `NA`.

## Usage

``` r
cnpj_add_ibge(x)
```

## Arguments

- x:

  A lazy table from
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_tbl.md)
  or
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md)
  with a `municipio` column.

## Value

A lazy table with the added column.

## Details

The crosswalk ships with the package. It comes from the Tesouro Nacional
list of SIAFI municipalities, whose codes the RFB uses, plus
municipalities created after that list was last updated.

The function stops if `x` already has a `municipio_ibge` column.

## Examples

``` r
query <- cnpj_tbl("estabelecimentos", dir = cnpj_example())
query |>
  dplyr::filter(uf == "AC") |>
  cnpj_add_ibge() |>
  dplyr::count(municipio, municipio_ibge, sort = TRUE) |>
  utils::head(3) |>
  dplyr::collect()
#> # A tibble: 3 × 3
#>   municipio municipio_ibge     n
#>   <chr>     <chr>          <dbl>
#> 1 0139      1200401           81
#> 2 0107      1200203           18
#> 3 0105      1200104            8
DBI::dbDisconnect(dbplyr::remote_con(query))
```
