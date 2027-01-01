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
cnpj_estabelecimentos_full(
  month = "latest",
  dir = NULL,
  base_url = NULL,
  ecf = NULL
)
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

- ecf:

  ECF snapshot to open with the month, in `YYYY-MM` format. For local
  builds, `NULL` opens the most recent snapshot if there is one, and
  `"latest"` stops if there is none. For remote builds, `NULL` opens no
  snapshot, and `"latest"` is not accepted.

## Value

A lazy `tbl_sql`.

## Details

The function needs `estabelecimentos`, `empresas` and all the lookup
tables of the month. It stops if one of them is missing or its build did
not finish. It also stops if a lookup table has a code in more than one
row, because the labels would repeat establishments. The error names the
table and the code.

[`cnpj_add_simples()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_simples.md)
and
[`cnpj_add_regime()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_regime.md)
also work on the result, if the tables that they need are built. The tax
regime comes from the ECF snapshot that `ecf` selects. Without these
tables, or with an incomplete build of them, the function still returns
the establishments.

The table holds its own connection open. Disconnect it after collecting
the results with `DBI::dbDisconnect(dbplyr::remote_con(query))`.

## Examples

``` r
# `cnpj_example()` is a small sample. Leave out `dir` to read your own build.
query <- cnpj_estabelecimentos_full(dir = cnpj_example())
query |>
  dplyr::filter(
    municipio_descricao == "SENA MADUREIRA",
    situacao_cadastral == "02"
  ) |>
  dplyr::select(cnpj, razao_social, municipio_descricao) |>
  dplyr::arrange(cnpj) |>
  dplyr::collect()
#> # A tibble: 5 × 3
#>   cnpj           razao_social                       municipio_descricao
#>   <chr>          <chr>                              <chr>              
#> 1 04109781000299 INDUSTRIAS REUNIDAS ACRE SA        SENA MADUREIRA     
#> 2 04513362000137 MUNICIPIO DE SENA MADUREIRA        SENA MADUREIRA     
#> 3 04513362000218 MUNICIPIO DE SENA MADUREIRA        SENA MADUREIRA     
#> 4 14150461000236 APOIO RURAL AGROPECUARIA LTDA      SENA MADUREIRA     
#> 5 14705637000198 COMITE EXECUTIVO CONSORCIO MURUMBA SENA MADUREIRA     

# Add the Simples option and the tax regime of 2024.
query |>
  cnpj_add_simples() |>
  cnpj_add_regime(2024) |>
  dplyr::count(opcao_simples, regime_tributario) |>
  dplyr::arrange(dplyr::desc(n)) |>
  utils::head(5) |>
  dplyr::collect()
#> # A tibble: 5 × 3
#>   opcao_simples regime_tributario     n
#>   <chr>         <chr>             <dbl>
#> 1 NA            NA                  209
#> 2 S             NA                  196
#> 3 N             NA                  100
#> 4 NA            LUCRO REAL           93
#> 5 NA            LUCRO PRESUMIDO      82
DBI::dbDisconnect(dbplyr::remote_con(query))
```
