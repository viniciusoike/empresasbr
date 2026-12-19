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
  Its connection must hold the lookup tables that the labels need.

## Value

A lazy table with the added columns.

## Details

The labelled columns are `cnae_fiscal`, `natureza_juridica`,
`motivo_situacao_cadastral`, `pais`, `municipio`,
`qualificacao_responsavel`, `qualificacao_socio`,
`qualificacao_representante_legal`, `situacao_cadastral`,
`matriz_filial` and `porte_empresa`.

## Examples

``` r
if (FALSE) { # interactive()
query <- cnpj_tbl("estabelecimentos")
query |>
  cnpj_add_labels() |>
  dplyr::count(situacao_cadastral_descricao) |>
  dplyr::collect()
DBI::dbDisconnect(dbplyr::remote_con(query))
}
```
