# Query establishments with company data and labels

Returns a lazy table of `estabelecimentos` joined with `empresas` by
`cnpj_basico`, with the 14-digit CNPJ
([`cnpj_add_cnpj()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_cnpj.md)),
the IBGE municipality code
([`cnpj_add_ibge()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_ibge.md))
and code labels
([`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md)).
Establishments without a company row keep `NA` in the company columns. A
`cnpj_basico` that appears more than once in `empresas` repeats its
establishments once per company row.

## Usage

``` r
cnpj_estabelecimentos_full(month = "latest", dir = NULL, base_url = NULL)
```

## Arguments

- month:

  A month in `YYYY-MM` format. `"latest"` selects the most recent
  locally built month; remote reads require an explicit month.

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

The function needs `estabelecimentos`, `empresas` and all the lookup
tables of the month. It stops if one of them is missing or its build did
not finish. It also stops if a lookup table has a code in more than one
row, because the labels would repeat establishments. The error names the
table and the code.

The table holds its own connection open. Disconnect it after collecting
the results with `DBI::dbDisconnect(dbplyr::remote_con(query))`.

## Examples

``` r
if (FALSE) { # interactive()
query <- cnpj_estabelecimentos_full()
query |>
  dplyr::filter(uf == "SP", situacao_cadastral == "02") |>
  dplyr::select(cnpj, razao_social, cnae_fiscal_descricao, municipio_ibge) |>
  utils::head(10) |>
  dplyr::collect()
DBI::dbDisconnect(dbplyr::remote_con(query))
}
```
