# empresasbr

[![R-CMD-check](https://github.com/viniciusoike/empresasbr/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/viniciusoike/empresasbr/actions/workflows/R-CMD-check.yaml)

empresasbr downloads the open CNPJ company registry published by the
Receita Federal, converts it to Parquet with DuckDB, and exposes it as
lazy dplyr tables. Version 0.2.0 will add the Simples Nacional and ECF
sources and a public Parquet host, so you can query a month without
building it.

## Installation

Install the released version from r-universe.

``` r

install.packages(
  "empresasbr",
  repos = c("https://viniciusoike.r-universe.dev", "https://cloud.r-project.org")
)
```

Install the development version from GitHub with pak.

``` r

pak::pak("viniciusoike/empresasbr")
```

The package needs the `unzip` command on your system. A full month takes
about 7.5 GB of ZIPs and 5.5 GB of Parquet, and disk use peaks at about
17 GB during the build.

## Example

Download and build two tables, then query them lazily.
[`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_tbl.md)
returns a lazy table, and
[`dplyr::collect()`](https://dplyr.tidyverse.org/reference/compute.html)
brings the result into R. The [Get
started](https://viniciusoike.github.io/empresasbr/articles/empresasbr.html)
article walks through the full workflow.

``` r

library(empresasbr)

cnpj_months()
cnpj_files("2026-09")
cnpj_download(month = "2026-09", tables = c("empresas", "estabelecimentos"))
cnpj_build(month = "2026-09", tables = c("empresas", "estabelecimentos"))

establishments <- cnpj_tbl("estabelecimentos", month = "2026-09")
result <- establishments |>
  dplyr::filter(uf == "SP", situacao_cadastral == "02") |>
  dplyr::select(cnpj_basico, cnae_fiscal, uf) |>
  utils::head(10) |>
  dplyr::collect()
DBI::dbDisconnect(dbplyr::remote_con(establishments))
```

[`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_estabelecimentos_full.md)
joins establishments with companies and adds the derived columns. The
labels come from the six lookup tables, which are small, so build them
first.

``` r

lookups <- c("cnaes", "motivos", "municipios", "naturezas", "paises", "qualificacoes")
cnpj_download(month = "2026-09", tables = lookups)
cnpj_build(month = "2026-09", tables = lookups)

full <- cnpj_estabelecimentos_full(month = "2026-09")
result <- full |>
  dplyr::filter(uf == "AC", situacao_cadastral == "02") |>
  dplyr::select(cnpj, razao_social, cnae_fiscal_descricao, municipio_ibge) |>
  dplyr::collect()
DBI::dbDisconnect(dbplyr::remote_con(full))
```

## Tables

[`cnpj_download()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_download.md)
and
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
accept these table names in `tables`. The [data
dictionary](https://viniciusoike.github.io/empresasbr/articles/data-dictionary.html)
describes their columns.

- `empresas`
- `estabelecimentos`
- `socios`
- `cnaes`
- `motivos`
- `municipios`
- `naturezas`
- `paises`
- `qualificacoes`

## Cache

[`cnpj_download()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_download.md)
stores the ZIP files in the user cache directory given by
`tools::R_user_dir("empresasbr", "cache")`, one subdirectory per month.
Set `options(empresasbr.cache_dir = "path")` to use another directory.
Running the download again skips complete files and resumes partial
ones.

[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
writes one Parquet file per ZIP under `parquet/<table>/` in the same
month directory, with a `manifest.csv`. Queries need only the Parquet
files and the manifest, so you can remove the ZIPs after a completed
build. Rebuilding still requires the ZIPs.

To query several tables on one connection, call
`con <- cnpj_connect(month = "2026-09")`, use
`dplyr::tbl(con, "empresas")`, and disconnect `con` when finished.

## Derived helpers

Derived helpers add columns to lazy tables without changing the Parquet
files.
[`cnpj_add_cnpj()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_cnpj.md)
adds the 14-digit CNPJ,
[`cnpj_add_ibge()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_ibge.md)
adds the IBGE municipality code, and
[`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_labels.md)
adds descriptions for coded columns.
[`cnpj_cnaes_secundarias()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_cnaes_secundarias.md)
returns one row per secondary CNAE.
[`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_estabelecimentos_full.md)
combines them over establishments joined with companies.

## Remote queries

[`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_tbl.md),
[`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_connect.md)
and
[`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_estabelecimentos_full.md)
can read a month from any HTTP(S) host that serves the published layout
and supports byte-range requests. Pass the base URL as `base_url` and an
explicit `month`. DuckDB then fetches the manifest and only the Parquet
bytes the query needs. A public host arrives in version 0.2.0.

## Data source

The data come from the CNPJ open data portal of the Receita Federal
(`https://arquivos.receitafederal.gov.br/`). The Receita Federal
documents the file layout in
[cnpj-metadados.pdf](https://www.gov.br/receitafederal/dados/cnpj-metadados.pdf).
