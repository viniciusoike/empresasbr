# Get started

empresasbr downloads the CNPJ company registry published monthly by the
Receita Federal, converts it to Parquet with DuckDB, and queries it as
lazy dplyr tables. The queries on this page run on a small sample that
ships with the package. The sample is not for analysis, because its few
hundred companies do not represent the companies in Brazil. The page
shows the code that downloads data, builds a month or reads from a
server, but does not run it.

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

## Try it on the sample

You can query the sample at once, without a download.
[`cnpj_example()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_example.md)
returns its path, and the query functions read it when you pass the path
as `dir`.

``` r

con <- cnpj_connect(dir = cnpj_example())

dplyr::tbl(con, "estabelecimentos") |>
  cnpj_add_labels() |>
  dplyr::count(situacao_cadastral_descricao) |>
  dplyr::arrange(dplyr::desc(n)) |>
  dplyr::collect()
#> # A tibble: 4 × 2
#>   situacao_cadastral_descricao     n
#>   <chr>                        <dbl>
#> 1 ATIVA                          624
#> 2 BAIXADA                        231
#> 3 INAPTA                          48
#> 4 SUSPENSA                        14

DBI::dbDisconnect(con)
```

The queries of local data on this page use `dir = cnpj_example()`. To
query a month that you built, leave out `dir`.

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
month. You do not need to change it. If you want the files in another
directory, for example on an external drive, set the
`empresasbr.cache_dir` option before you download. Queries without `dir`
then read that directory too.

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

establishments <- cnpj_tbl(
  "estabelecimentos",
  month = "2026-11",
  dir = cnpj_example()
)

active_sp <- establishments |>
  dplyr::filter(uf == "SP", situacao_cadastral == "02") |>
  dplyr::count(cnae_fiscal, sort = TRUE) |>
  dplyr::collect()
active_sp
#> # A tibble: 93 × 2
#>    cnae_fiscal     n
#>    <chr>       <dbl>
#>  1 8411600        15
#>  2 7020400         8
#>  3 9430800         8
#>  4 5611201         8
#>  5 6462000         7
#>  6 9499500         6
#>  7 9312300         4
#>  8 7210000         4
#>  9 4646001         3
#> 10 7911200         3
#> # ℹ 83 more rows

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

con <- cnpj_connect(month = "2026-11", dir = cnpj_example())

companies <- dplyr::tbl(con, "empresas")
establishments <- dplyr::tbl(con, "estabelecimentos")

head_offices <- establishments |>
  dplyr::filter(matriz_filial == "1", situacao_cadastral == "02") |>
  dplyr::inner_join(companies, by = "cnpj_basico") |>
  dplyr::count(porte_empresa, sort = TRUE) |>
  dplyr::collect()
head_offices
#> # A tibble: 3 × 2
#>   porte_empresa     n
#>   <chr>         <dbl>
#> 1 05              261
#> 2 01               88
#> 3 03               47

DBI::dbDisconnect(con)
```

In `porte_empresa`, `01` is a micro company, `03` is a small company and
`05` is any other company.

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

establishments <- cnpj_tbl(
  "estabelecimentos",
  month = "2026-11",
  dir = cnpj_example()
)

labelled <- establishments |>
  dplyr::filter(uf == "AC", situacao_cadastral == "02") |>
  cnpj_add_cnpj() |>
  cnpj_add_ibge() |>
  cnpj_add_labels() |>
  dplyr::select(cnpj, cnae_fiscal, municipio_descricao, municipio_ibge) |>
  dplyr::arrange(cnpj) |>
  dplyr::collect()
labelled
#> # A tibble: 117 × 4
#>    cnpj           cnae_fiscal municipio_descricao municipio_ibge
#>    <chr>          <chr>       <chr>               <chr>         
#>  1 02485593000159 4753900     RIO BRANCO          1200401       
#>  2 02688355000140 6491300     RIO BRANCO          1200401       
#>  3 02863679000178 6492100     RIO BRANCO          1200401       
#>  4 03268697000174 9430800     XAPURI              1200708       
#>  5 03850176000120 9430800     XAPURI              1200708       
#>  6 04039277000189 8411600     RIO BRANCO          1200401       
#>  7 04059671000189 8411600     MANCIO LIMA         1200336       
#>  8 04059671000260 8411600     MANCIO LIMA         1200336       
#>  9 04066007000167 8412400     RIO BRANCO          1200401       
#> 10 04076733000160 8411600     PLACIDO DE CASTRO   1200385       
#> # ℹ 107 more rows

secondary <- establishments |>
  dplyr::filter(uf == "AC") |>
  cnpj_cnaes_secundarias() |>
  dplyr::count(cnae_secundaria) |>
  cnpj_add_labels() |>
  dplyr::arrange(dplyr::desc(n), cnae_secundaria) |>
  dplyr::collect()
secondary
#> # A tibble: 374 × 3
#>    cnae_secundaria cnae_secundaria_descricao                                   n
#>    <chr>           <chr>                                                   <dbl>
#>  1 4742300         Comércio varejista de material elétrico                    23
#>  2 4782201         Comércio varejista de calçados                             22
#>  3 4744001         Comércio varejista de ferragens e ferramentas              20
#>  4 4744099         Comércio varejista de materiais de construção em geral     20
#>  5 4930202         Transporte rodoviário de carga, exceto produtos perigo…    16
#>  6 4781400         Comércio varejista de artigos do vestuário e acessórios    15
#>  7 4723700         Comércio varejista de bebidas                              14
#>  8 4712100         Comércio varejista de mercadorias em geral, com predom…    13
#>  9 4751201         Comércio varejista especializado de equipamentos e sup…    13
#> 10 4755503         Comercio varejista de artigos de cama, mesa e banho        13
#> # ℹ 364 more rows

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
Both work on lazy tables with `cnpj_basico` from
[`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md)
and
[`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_estabelecimentos_full.md).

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

con <- cnpj_connect(month = "2026-11", dir = cnpj_example())

regimes <- dplyr::tbl(con, "empresas") |>
  cnpj_add_simples() |>
  cnpj_add_regime(2024) |>
  dplyr::count(opcao_simples, regime_tributario, sort = TRUE) |>
  dplyr::collect()
regimes
#> # A tibble: 25 × 3
#>    opcao_simples regime_tributario     n
#>    <chr>         <chr>             <dbl>
#>  1 NA            NA                  108
#>  2 S             NA                   83
#>  3 NA            LUCRO PRESUMIDO      51
#>  4 N             NA                   48
#>  5 NA            LUCRO REAL           47
#>  6 NA            ISENTO DO IRPJ       35
#>  7 NA            IMUNE DE IRPJ        34
#>  8 N             LUCRO PRESUMIDO      10
#>  9 N             LUCRO REAL            8
#> 10 N             ISENTO DO IRPJ        7
#> # ℹ 15 more rows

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
You can also pass the result to
[`cnpj_add_simples()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_simples.md)
and
[`cnpj_add_regime()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_regime.md).

``` r

full <- cnpj_estabelecimentos_full(month = "2026-11", dir = cnpj_example())

result <- full |>
  dplyr::filter(
    municipio_descricao == "CRUZEIRO DO SUL",
    situacao_cadastral == "02"
  ) |>
  dplyr::select(cnpj, razao_social, municipio_ibge) |>
  dplyr::arrange(cnpj) |>
  dplyr::collect()
result
#> # A tibble: 13 × 3
#>    cnpj           razao_social                              municipio_ibge
#>    <chr>          <chr>                                     <chr>         
#>  1 10177053000306 RENACON IMP. E EXP.LTDA                   1200203       
#>  2 10617098000265 DYNAMIC SERVICOS LTDA                     1200203       
#>  3 14150461000589 APOIO RURAL AGROPECUARIA LTDA             1200203       
#>  4 14340491000124 ESTORIL INDUSTRIA E COMERCIO LTDA         1200203       
#>  5 14340491000205 ESTORIL INDUSTRIA E COMERCIO LTDA         1200203       
#>  6 27390332000186 ACAI NATIVIDA LTDA                        1200203       
#>  7 27390332000429 ACAI NATIVIDA LTDA                        1200203       
#>  8 27390332000500 ACAI NATIVIDA LTDA                        1200203       
#>  9 37467216000171 LOCARAUTO VEICULOS LTDA                   1200203       
#> 10 42767382000123 ENERGIAS DO ACRE SPE LTDA                 1200203       
#> 11 45995814000141 SYAGRUS LTDA                              1200203       
#> 12 52571897000107 DISTRIMULTI DISTRIBUICAO E LOGISTICA LTDA 1200203       
#> 13 65201019000141 MEDSUL LTDA                               1200203

DBI::dbDisconnect(dbplyr::remote_con(full))
```

Establishments without a company row keep `NA` in the company columns.

## Duplicated keys

Within each ZIP file, the build drops exact copies and blank rows that
share a key. It keeps the other rows with the same key, and warns about
them.
[`cnpj_duplicates()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_duplicates.md)
returns those rows. In the sample, only `regime_tributario` has them.
For this table, `month` is the ECF snapshot.

``` r

duplicates <- cnpj_duplicates(
  "regime_tributario",
  month = "2026-12",
  dir = cnpj_example()
)

duplicates |>
  dplyr::filter(ano == 2020) |>
  dplyr::select(ano, cnpj, cnpj_da_scp, forma_de_tributacao) |>
  dplyr::arrange(cnpj, forma_de_tributacao) |>
  dplyr::collect()
#> # A tibble: 9 × 4
#>     ano cnpj               cnpj_da_scp forma_de_tributacao      
#>   <int> <chr>              <chr>       <chr>                    
#> 1  2020 09.556.974/0001-20 0           LUCRO PRESUMIDO          
#> 2  2020 09.556.974/0001-20 0           LUCRO REAL               
#> 3  2020 12.303.140/0001-18 0           LUCRO PRESUMIDO/ARBITRADO
#> 4  2020 12.303.140/0001-18 0           LUCRO PRESUMIDO/ARBITRADO
#> 5  2020 19.631.544/0001-80 0           LUCRO PRESUMIDO          
#> 6  2020 19.631.544/0001-80 0           LUCRO PRESUMIDO/REAL     
#> 7  2020 19.631.544/0001-80 0           LUCRO PRESUMIDO/REAL     
#> 8  2020 23.266.632/0001-05 0           LUCRO PRESUMIDO          
#> 9  2020 23.266.632/0001-05 0           LUCRO REAL

DBI::dbDisconnect(dbplyr::remote_con(duplicates))
```

Some of these rows are equal because they come from two ZIP files. The
source lists a company with a mixed regime, such as
`LUCRO PRESUMIDO/ARBITRADO`, in the file of each regime.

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
