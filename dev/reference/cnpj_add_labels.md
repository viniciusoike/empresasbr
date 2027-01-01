# Add code labels

Adds a `<column>_descricao` label after each coded column found in `x`.
Labels for CNAEs, legal natures, status reasons, countries,
municipalities and qualifications come from the lookup tables published
with the same month. Labels for `situacao_cadastral`, `matriz_filial`
and `porte_empresa` come from the RFB layout and ship with the package.
Codes without a label get `NA`.

## Usage

``` r
cnpj_add_labels(x)
```

## Arguments

- x:

  A lazy table from
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_tbl.md)
  or
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md).
  Its connection must hold the lookup tables of the labels to add.

## Value

A lazy table with the added columns.

## Details

The labelled columns are `cnae_fiscal`, `cnae_secundaria` from
[`cnpj_cnaes_secundarias()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cnaes_secundarias.md),
`natureza_juridica`, `motivo_situacao_cadastral`, `pais`, `municipio`,
`qualificacao_responsavel`, `qualificacao_socio`,
`qualificacao_representante_legal`, `situacao_cadastral`,
`matriz_filial` and `porte_empresa`. For example, `cnae_secundaria` gets
its label in `cnae_secundaria_descricao`.

The function never changes a label that `x` already has. It adds the
labels that are missing, and stops if there are none to add.

## Country codes

The source writes some country codes without their leading zeros. A
`pais` of one or two digits gets the label of the code with three
digits, so `23` gets the label of `023`. Empty values, `0` and `00` get
`NA`. The `pais` column itself does not change.

## Repeated codes

The labels never change the number of rows of `x`. The function stops if
a lookup table that it needs has a code in more than one row, and the
error names the table and the code. To add the other labels, remove the
column with that code from `x` first.

## Examples

``` r
query <- cnpj_tbl("estabelecimentos", dir = cnpj_example())
query |>
  cnpj_add_labels() |>
  dplyr::count(
    situacao_cadastral,
    situacao_cadastral_descricao,
    sort = TRUE
  ) |>
  dplyr::collect()
#> # A tibble: 4 × 3
#>   situacao_cadastral situacao_cadastral_descricao     n
#>   <chr>              <chr>                        <dbl>
#> 1 02                 ATIVA                          624
#> 2 08                 BAIXADA                        231
#> 3 04                 INAPTA                          48
#> 4 03                 SUSPENSA                        14
DBI::dbDisconnect(dbplyr::remote_con(query))
```
