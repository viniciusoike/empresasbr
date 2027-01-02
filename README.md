# empresasbr <a href="https://viniciusoike.github.io/empresasbr/"><img src="man/figures/logo.png" align="right" height="139" alt="empresasbr website" /></a>

<!-- badges: start -->
[![R-CMD-check](https://github.com/viniciusoike/empresasbr/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/viniciusoike/empresasbr/actions/workflows/R-CMD-check.yaml)
[![r-universe](https://viniciusoike.r-universe.dev/badges/empresasbr)](https://viniciusoike.r-universe.dev/empresasbr)
[![Lifecycle: experimental](https://img.shields.io/badge/lifecycle-experimental-orange.svg)](https://lifecycle.r-lib.org/articles/stages.html#experimental)
<!-- badges: end -->

empresasbr downloads the open CNPJ company registry published by Brazil's
Federal Revenue Service (Receita Federal), converts it to Parquet with DuckDB,
and exposes it as lazy dplyr tables. The CNPJ is the national identification
number of Brazilian companies. The package also covers two sources on taxes:
the companies in Simples Nacional, a simplified regime for small businesses, and
the regime that other companies declare in the ECF, their annual income tax
return.

## Installation

Install the released version from CRAN.

```r
install.packages("empresasbr")
```

Or install the development version from GitHub with pak.

```r
pak::pak("viniciusoike/empresasbr")
```

`cnpj_build()` needs the `unzip` command on the `PATH`.

## Example

The package ships with a small sample of one month, so you can try the queries
before a download. `cnpj_tbl()` returns a lazy table, and `dplyr::collect()`
brings the result into R.

```r
library(empresasbr)

establishments <- cnpj_tbl("estabelecimentos", dir = cnpj_example())
establishments |>
  dplyr::filter(uf == "SP", situacao_cadastral == "02") |>
  dplyr::count(cnae_fiscal) |>
  cnpj_add_labels() |>
  dplyr::arrange(dplyr::desc(n), cnae_fiscal) |>
  utils::head(5) |>
  dplyr::collect()
DBI::dbDisconnect(dbplyr::remote_con(establishments))
```

The sample is not for analysis, because its few hundred companies do not
represent the companies in Brazil. The
[Get started](https://viniciusoike.github.io/empresasbr/articles/empresasbr.html)
article walks through the full workflow.

## Download a month

A full month is a large download. In `2026-11`, the ZIP files of
`estabelecimentos` have 5.5 GB, those of `empresas` 1.4 GB and those of `socios`
0.7 GB. The six lookup tables have less than 0.1 MB together. `cnpj_files()`
lists the files of a month with their sizes.

```r
cnpj_months()
cnpj_files("2026-11")
cnpj_download(month = "2026-11", tables = c("empresas", "estabelecimentos"))
cnpj_build(month = "2026-11", tables = c("empresas", "estabelecimentos"))
```

Queries without `dir` read the months that you built.

```r
establishments <- cnpj_tbl("estabelecimentos", month = "2026-11")
```

`cnpj_estabelecimentos_full()` joins establishments with companies and adds
the derived columns. The labels come from the six lookup tables, which are
small, so build them first.

```r
lookups <- c("cnaes", "motivos", "municipios", "naturezas", "paises", "qualificacoes")
cnpj_download(month = "2026-11", tables = lookups)
cnpj_build(month = "2026-11", tables = lookups)

full <- cnpj_estabelecimentos_full(month = "2026-11")
result <- full |>
  dplyr::filter(uf == "AC", situacao_cadastral == "02") |>
  dplyr::select(cnpj, razao_social, cnae_fiscal_descricao, municipio_ibge) |>
  dplyr::collect()
DBI::dbDisconnect(dbplyr::remote_con(full))
```

## Tables

`cnpj_download()` and `cnpj_build()` accept these table names in `tables`.
The [data dictionary](https://viniciusoike.github.io/empresasbr/articles/data-dictionary.html)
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
- `simples`
- `regime_tributario`
- `imunes_isentas`

`regime_tributario` holds the tax regime that companies declare in the ECF,
their annual income tax return. It covers lucro real, lucro presumido and
lucro arbitrado. Each source file has one row per company, year, SCP (silent
partnership) and regime. A company can have several rows in a year. It files
one return for each SCP. A mixed regime, such as `LUCRO PRESUMIDO/REAL`,
appears once in each source file it names. In a few cases, the source gives
conflicting regimes. The build keeps all these rows.

`imunes_isentas` holds the ECF returns of entities that are immune or
exempt from the income tax. Each row is one return for one period, from
`dt_ini` to `dt_fin`, so a company can have several rows in a year. The table
also has the entity's name, type, CNAE and legal nature, which
`regime_tributario` lacks. Names keep the broken accents of the source, and
`cod_scp` holds free codes before 2017.

The ECF files are not monthly. The source replaces them from time to time. The
package stores them in a snapshot, labeled with the month in which the source
last changed the files, and `month` selects a snapshot for these tables.

```r
cnpj_download(tables = c("regime_tributario", "imunes_isentas"))
cnpj_build(tables = c("regime_tributario", "imunes_isentas"))
regimes <- cnpj_tbl("regime_tributario")
exempt <- cnpj_tbl("imunes_isentas")
```

## Cache

`cnpj_download()` stores the ZIP files in the user cache directory given by
`tools::R_user_dir("empresasbr", "cache")`, one subdirectory per month. Set
`options(empresasbr.cache_dir = "path")` to use another directory. Running
the download again skips complete files and resumes partial ones. ECF
snapshots go in `ecf/<YYYY-MM>/`, with the same layout as a month.

`cnpj_build()` writes one Parquet file per ZIP under `parquet/<table>/` in
the same month directory, with a `manifest.csv`. Queries need only the
Parquet files and the manifest, so you can remove the ZIPs after a completed
build. Rebuilding still requires the ZIPs.

The package never deletes a month by itself. `cnpj_cache()` lists the months
and ECF snapshots on disk with their sizes, and `cnpj_cache_clear()` deletes
them.

```r
cnpj_cache()
cnpj_cache_clear("2026-11", what = "zip") # deletes the ZIPs already built
cnpj_cache_clear("2026-10") # deletes the whole month
cnpj_cache_clear("2026-10", source = "ecf") # deletes an ECF snapshot
```

`cnpj_cache_clear()` deletes only the files that the package wrote, so your
own files in these folders stay.

The nine registry tables of a month take about 7.5 GB of ZIPs and 5.5 GB of
Parquet, and disk use peaks at about 17 GB during the build. `simples` adds
about 0.3 GB of ZIP and 0.2 GB of Parquet.

To query several tables on one connection, call
`con <- cnpj_connect(month = "2026-11")`, use `dplyr::tbl(con, "empresas")`,
and disconnect `con` when finished. The connection also has the ECF tables of
a built snapshot. Use the `ecf` argument to choose the snapshot. Their `cnpj`
column has punctuation, such as `00.000.000/0000-00`. Without it, the first eight
characters match `cnpj_basico`.

## Derived helpers

Derived helpers add columns to lazy tables without changing the Parquet
files. `cnpj_add_cnpj()` adds the 14-digit CNPJ, `cnpj_add_ibge()` adds the
IBGE municipality code, and `cnpj_add_labels()` adds descriptions for coded
columns. `cnpj_cnaes_secundarias()` returns one row per secondary CNAE.
`cnpj_estabelecimentos_full()` joins establishments with companies and applies
`cnpj_add_cnpj()`, `cnpj_add_ibge()` and `cnpj_add_labels()`.

`cnpj_add_simples()` adds the Simples Nacional and MEI options of each company.
`cnpj_add_regime()` adds the tax regime of each company in one year. They read
the `simples`, `regime_tributario` and `imunes_isentas` tables, so build these
first and use `cnpj_connect()` or `cnpj_estabelecimentos_full()`.

```r
cnpj_download(month = "2026-11", tables = "simples")
cnpj_build(month = "2026-11", tables = "simples")

con <- cnpj_connect(month = "2026-11")
result <- dplyr::tbl(con, "empresas") |>
  cnpj_add_simples() |>
  cnpj_add_regime(2024) |>
  dplyr::count(opcao_simples, regime_tributario) |>
  dplyr::collect()
DBI::dbDisconnect(con)
```

`opcao_simples` is `S`, `N` or, for companies that are not in `simples`, `NA`.
Companies in Simples Nacional do not file the ECF, so their
`regime_tributario` is usually `NA`. The source does not have every regime in
every year. `cnpj_add_regime()` warns about the missing ones.

## Remote queries

`cnpj_tbl()`, `cnpj_connect()`, `cnpj_estabelecimentos_full()` and
`cnpj_duplicates()` can read a build that you host yourself over HTTP(S). There
is no public host.
The server must hold `<month>/parquet/manifest.csv` and the files it lists,
and it must support byte-range requests. ECF snapshots go in
`ecf/<YYYY-MM>/parquet/`. Pass the server's URL as `base_url` with an
explicit `month`. DuckDB then fetches the manifest and only the Parquet bytes
the query needs. The first remote read downloads DuckDB's `httpfs`
extension, and `?cnpj_connect` explains how to keep it between R sessions.

## Data source

The data come from the CNPJ open data portal of the Receita Federal
(<https://arquivos.receitafederal.gov.br/>, folder `Dados/Cadastros/CNPJ`). The Receita Federal documents
the file layout in
[cnpj-metadados.pdf](https://www.gov.br/receitafederal/dados/cnpj-metadados.pdf).
The ECF tables come from the folder `Dados/Obrigacoes_Acessorias/ECF` of the
same portal.
