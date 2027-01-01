# Add Simples Nacional and MEI options

Adds `opcao_simples` and `opcao_mei` from the `simples` table of the
same month as the last columns. Both are `S` or `N`. Simples Nacional is
the simplified tax regime for small companies, and MEI is the regime for
individual microentrepreneurs. Companies that are not in `simples` get
`NA`.

## Usage

``` r
cnpj_add_simples(x)
```

## Arguments

- x:

  A lazy table from
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md)
  or
  [`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_estabelecimentos_full.md)
  with a `cnpj_basico` column. Its connection must have the `simples`
  table.
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_tbl.md)
  opens one table only, so its connection does not have it.

## Value

A lazy table with the added columns.

## Details

The result has the same rows as `x`. All establishments of a company get
the values of the company. If `simples` has different values for a
company, the column has both, as `N; S`.

The function never changes an option that `x` already has. If `x` has
one of the two columns, it adds the other. If `x` has both, it stops.

## Examples

``` r
con <- cnpj_connect(dir = cnpj_example())
dplyr::tbl(con, "empresas") |>
  cnpj_add_simples() |>
  dplyr::count(opcao_simples, opcao_mei, sort = TRUE) |>
  dplyr::collect()
#> # A tibble: 3 × 3
#>   opcao_simples opcao_mei     n
#>   <chr>         <chr>     <dbl>
#> 1 NA            NA          290
#> 2 S             N            87
#> 3 N             N            83
DBI::dbDisconnect(con)
```
