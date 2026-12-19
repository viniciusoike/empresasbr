# Municipal analysis

This page counts active establishments by municipality in November 2026.
The query below needs a local build, so it is shown but not run. Its
result ships with this vignette as `municipal-2026-11.csv`, one row per
municipality, and the table and chart read that file.

## The query

[`cnpj_add_ibge()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_ibge.md)
adds `municipio_ibge`, the 7-digit IBGE code of each municipality. The
Receita Federal uses its own 4-digit municipality codes, taken from
SIAFI, in the `municipio` column. The IBGE code lets you join the result
with census and other official data.
[`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md)
adds the municipality name as `municipio_descricao`.

``` r

library(empresasbr)

month <- "2026-11"
to <- as.Date(paste0(month, "-01"))
from <- seq(to, by = "-12 months", length.out = 2)[2]

establishments <- cnpj_tbl("estabelecimentos", month = month)

municipal <- establishments |>
  dplyr::filter(situacao_cadastral == "02") |>
  dplyr::select(municipio, matriz_filial, data_inicio_atividades) |>
  cnpj_add_ibge() |>
  cnpj_add_labels() |>
  dplyr::group_by(municipio_ibge, municipio_descricao) |>
  dplyr::summarise(
    ativos = dplyr::n(),
    matrizes_ativas = sum(as.integer(matriz_filial == "1"), na.rm = TRUE),
    abertos_12m = sum(
      dplyr::coalesce(
        as.integer(
          data_inicio_atividades >= !!from & data_inicio_atividades < !!to
        ),
        0L
      ),
      na.rm = TRUE
    ),
    .groups = "drop"
  ) |>
  dplyr::collect() |>
  dplyr::rename(municipio = municipio_descricao)

DBI::dbDisconnect(dbplyr::remote_con(establishments))

states <- utils::read.csv(
  system.file("municipios_ibge.csv", package = "empresasbr"),
  colClasses = "character"
)
municipal <- dplyr::left_join(
  municipal,
  unique(states[c("municipio_ibge", "uf")]),
  by = "municipio_ibge"
)
```

The state comes from the IBGE code, because a few establishments carry a
`uf` that disagrees with their municipality code.

`ativos` counts establishments with `situacao_cadastral == "02"`
(active). `matrizes_ativas` counts the head offices among them, and
`abertos_12m` counts those that started activity in the 12 months before
November 2026.

Code `9707` stands for establishments abroad. It has no IBGE equivalent,
so its row keeps `municipio_ibge = NA` and has no state.

## Municipalities with the most active establishments

``` r

municipal <- utils::read.csv(
  "municipal-2026-11.csv",
  colClasses = c(uf = "character", municipio_ibge = "character"),
  encoding = "UTF-8"
)

top <- municipal[order(municipal$ativos, decreasing = TRUE), ]
top <- utils::head(top, 20)
```

| Municipality | UF | IBGE code | Active | Head offices | Opened in 12 months |
|:---|:---|:---|---:|---:|---:|
| SAO PAULO | SP | 3550308 | 2,790,071 | 2,704,189 | 494,960 |
| RIO DE JANEIRO | RJ | 3304557 | 1,084,213 | 1,048,197 | 181,676 |
| BELO HORIZONTE | MG | 3106200 | 548,716 | 530,672 | 93,428 |
| BRASILIA | DF | 5300108 | 491,557 | 472,517 | 97,942 |
| CURITIBA | PR | 4106902 | 484,075 | 465,709 | 85,774 |
| FORTALEZA | CE | 2304400 | 353,382 | 339,057 | 71,994 |
| SALVADOR | BA | 2927408 | 340,704 | 329,244 | 62,646 |
| GOIANIA | GO | 5208707 | 332,706 | 321,750 | 64,790 |
| PORTO ALEGRE | RS | 4314902 | 297,048 | 283,568 | 50,093 |
| CAMPINAS | SP | 3509502 | 234,693 | 225,268 | 39,705 |
| MANAUS | AM | 1302603 | 227,093 | 215,796 | 51,060 |
| RECIFE | PE | 2611606 | 216,868 | 205,974 | 38,936 |
| GUARULHOS | SP | 3518800 | 210,652 | 202,599 | 43,691 |
| FLORIANOPOLIS | SC | 4205407 | 161,017 | 154,956 | 30,155 |
| RIBEIRAO PRETO | SP | 3543402 | 158,318 | 152,435 | 27,191 |
| CAMPO GRANDE | MS | 5002704 | 158,225 | 151,700 | 31,502 |
| UBERLANDIA | MG | 3170206 | 150,537 | 144,265 | 29,815 |
| SOROCABA | SP | 3552205 | 141,678 | 137,134 | 26,224 |
| SAO BERNARDO DO CAMPO | SP | 3548708 | 136,535 | 132,652 | 24,252 |
| JOINVILLE | SC | 4209102 | 135,527 | 129,062 | 27,004 |

![Horizontal bar chart of the 20 municipalities with the most active
establishments in November
2026.](municipal-analysis_files/figure-html/chart-1.png)
