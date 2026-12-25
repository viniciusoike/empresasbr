# Get started

empresasbr downloads the CNPJ company registry published monthly by the
Receita Federal, converts it to Parquet with DuckDB, and queries it as
lazy dplyr tables. The examples on this page need the network or a built
month, so the page shows the code without running it.

## Install

Install the released version from r-universe.

``` r

install.packages(
  "empresasbr",
  repos = c("https://viniciusoike.r-universe.dev", "https://cloud.r-project.org")
)
```

Or install the development version from GitHub with pak.

``` r

pak::pak("viniciusoike/empresasbr")
```

Then load the package.

``` r

library(empresasbr)
```

## Download and build a month

[`cnpj_months()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_months.md)
lists the published months, and
[`cnpj_files()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_files.md)
lists the ZIP files of one month with their sizes.

``` r

cnpj_months()
cnpj_files("2026-11")
```

[`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
has no default for `tables`, because a full month takes several
gigabytes. Pick the tables you need. The labels used later on this page
also need the six lookup tables.

``` r

tables <- c(
  "empresas",
  "estabelecimentos",
  "cnaes",
  "motivos",
  "municipios",
  "naturezas",
  "paises",
  "qualificacoes"
)
cnpj_download(month = "2026-11", tables = tables)
cnpj_build(month = "2026-11", tables = tables)
```

Running
[`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
again skips complete files and resumes partial ones.
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
writes one Parquet file per ZIP and a `manifest.csv`. It reports rows
per table and warns about empty files and duplicated keys.

## The cache

Downloads and builds go to a user cache directory, one subdirectory per
month. Set the `empresasbr.cache_dir` option to use another directory,
for example an external drive.

``` r

options(empresasbr.cache_dir = "/Volumes/data/empresasbr")
```

The download, build and query functions also take a `dir` argument that
overrides the option for one call. Queries need only the Parquet files
and the manifest, so you can remove the ZIP files after a completed
build. Rebuilding needs the ZIPs again.

## Query one table

[`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_tbl.md)
returns a lazy table. dplyr verbs build a SQL query, and
[`dplyr::collect()`](https://dplyr.tidyverse.org/reference/compute.html)
runs it and reads only the result into R. The lazy table holds its own
DuckDB connection, so disconnect it when you finish.

``` r

establishments <- cnpj_tbl("estabelecimentos", month = "2026-11")

active_sp <- establishments |>
  dplyr::filter(uf == "SP", situacao_cadastral == "02") |>
  dplyr::count(cnae_fiscal, sort = TRUE) |>
  dplyr::collect()

DBI::dbDisconnect(dbplyr::remote_con(establishments))
```

`month = "latest"`, the default, selects the most recent month built
locally.

## Query several tables

[`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md)
opens one connection with a view per table in the month’s manifest. It
leaves out tables whose build did not finish, with a warning. Use
[`dplyr::tbl()`](https://dplyr.tidyverse.org/reference/tbl.html) on it
for each table, and disconnect the connection when you finish.

``` r

con <- cnpj_connect(month = "2026-11")

companies <- dplyr::tbl(con, "empresas")
establishments <- dplyr::tbl(con, "estabelecimentos")

head_offices <- establishments |>
  dplyr::filter(matriz_filial == "1", situacao_cadastral == "02") |>
  dplyr::inner_join(companies, by = "cnpj_basico") |>
  dplyr::count(porte_empresa) |>
  dplyr::collect()

DBI::dbDisconnect(con)
```

## Derived columns

The derived helpers add columns to a lazy table without changing the
Parquet files.

- [`cnpj_add_cnpj()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_cnpj.md)
  adds `cnpj`, the 14-digit CNPJ as character.
- [`cnpj_add_ibge()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_ibge.md)
  adds `municipio_ibge`, the 7-digit IBGE municipality code.
- [`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md)
  adds a `<column>_descricao` label after each coded column, such as
  `cnae_fiscal_descricao` and `municipio_descricao`.
- [`cnpj_cnaes_secundarias()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cnaes_secundarias.md)
  returns one row per establishment and secondary CNAE.

``` r

establishments <- cnpj_tbl("estabelecimentos", month = "2026-11")

labelled <- establishments |>
  dplyr::filter(uf == "AC", situacao_cadastral == "02") |>
  cnpj_add_cnpj() |>
  cnpj_add_ibge() |>
  cnpj_add_labels() |>
  dplyr::select(cnpj, cnae_fiscal_descricao, municipio_descricao, municipio_ibge) |>
  dplyr::collect()

secondary <- establishments |>
  dplyr::filter(uf == "AC") |>
  cnpj_cnaes_secundarias() |>
  dplyr::count(cnae_secundaria, sort = TRUE) |>
  dplyr::collect()

DBI::dbDisconnect(dbplyr::remote_con(establishments))
```

[`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md)
reads the lookup tables of the same month, so it works on tables from
[`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_tbl.md)
and
[`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md)
when the lookups are built.

## Simples Nacional and tax regime

[`cnpj_add_simples()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_simples.md)
adds `opcao_simples` and `opcao_mei`, which are `S` or `N`.
[`cnpj_add_regime()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_regime.md)
adds `regime_tributario`, the tax regime of the company in one year.
Both work on any lazy table with `cnpj_basico`.

They need three more tables. `simples` is part of each month.
`regime_tributario` and `imunes_isentas` come from the ECF, the annual
income tax return, and are not monthly.

``` r

cnpj_download(month = "2026-11", tables = "simples")
cnpj_build(month = "2026-11", tables = "simples")

ecf_tables <- c("regime_tributario", "imunes_isentas")
cnpj_download(tables = ecf_tables)
cnpj_build(tables = ecf_tables)
```

[`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md)
opens the month and the most recent ECF snapshot on one connection.

``` r

con <- cnpj_connect(month = "2026-11")

regimes <- dplyr::tbl(con, "empresas") |>
  cnpj_add_simples() |>
  cnpj_add_regime(2024) |>
  dplyr::count(opcao_simples, regime_tributario) |>
  dplyr::collect()

DBI::dbDisconnect(con)
```

Companies without a return in the year get `NA` in `regime_tributario`.
Companies in Simples Nacional do not file the ECF, so they usually get
`NA`. A company with several regimes in the year gets all of them in one
value, such as `ISENTO DO IRPJ; LUCRO PRESUMIDO`.

The source does not have every regime in every year. For example, lucro
presumido starts in 2019.
[`cnpj_add_regime()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_regime.md)
warns about the regimes that are missing from the year.

## Establishments with company data

[`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_estabelecimentos_full.md)
joins establishments with companies by `cnpj_basico` and applies
[`cnpj_add_cnpj()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_cnpj.md),
[`cnpj_add_ibge()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_ibge.md)
and
[`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md).

``` r

full <- cnpj_estabelecimentos_full(month = "2026-11")

result <- full |>
  dplyr::filter(uf == "AC", situacao_cadastral == "02") |>
  dplyr::select(cnpj, razao_social, cnae_fiscal_descricao, municipio_ibge) |>
  dplyr::collect()

DBI::dbDisconnect(dbplyr::remote_con(full))
```

Establishments without a company row keep `NA` in the company columns.

## Duplicated keys

The build drops exact copies and blank rows that share a key. It keeps
rows with the same key and different values, and warns about them.
[`cnpj_duplicates()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_duplicates.md)
returns those rows.

``` r

duplicates <- cnpj_duplicates("empresas", month = "2026-11")
dplyr::collect(duplicates)
DBI::dbDisconnect(dbplyr::remote_con(duplicates))
```

`socios` has no key, so
[`cnpj_duplicates()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_duplicates.md)
does not accept it.

## Remote reads

[`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_tbl.md),
[`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md),
[`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_estabelecimentos_full.md)
and
[`cnpj_duplicates()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_duplicates.md)
can read a published build over HTTP(S). Pass the base URL as `base_url`
and an explicit month. The server must hold
`<month>/parquet/manifest.csv` and the files it lists, and it must
support byte-range requests.

``` r

establishments <- cnpj_tbl(
  "estabelecimentos",
  month = "2026-11",
  base_url = "https://example.com/cnpj"
)

result <- establishments |>
  dplyr::filter(uf == "RR") |>
  dplyr::count(situacao_cadastral) |>
  dplyr::collect()

DBI::dbDisconnect(dbplyr::remote_con(establishments))
```

DuckDB fetches the manifest and only the Parquet bytes the query needs.
Remote reads do not download the source ZIPs. The first remote read
downloads DuckDB’s `httpfs` extension. Each R session may download it
again, and
[`?cnpj_connect`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md)
explains how to keep it.
