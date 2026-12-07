# Builds vignettes/municipal-<month>.csv, the aggregate used by the
# "Municipal analysis" vignette. Run this script from the package root. It
# needs a local build of `estabelecimentos` and the lookup tables for the
# month below, and collects only the aggregate.

month <- "2026-11"

# Setup -------------------------------------------------------------------

output <- file.path("vignettes", paste0("municipal-", month, ".csv"))

# The 12 months before the reference month: [from, to).
to <- as.Date(paste0(month, "-01"))
from <- seq(to, by = "-12 months", length.out = 2)[2]

# Aggregate ---------------------------------------------------------------

establishments <- empresasbr::cnpj_tbl("estabelecimentos", month = month)

active <- establishments |>
  dplyr::filter(situacao_cadastral == "02") |>
  dplyr::select(municipio, matriz_filial, data_inicio_atividades) |>
  empresasbr::cnpj_add_ibge() |>
  empresasbr::cnpj_add_labels()

municipal <- active |>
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
  dplyr::collect()

DBI::dbDisconnect(dbplyr::remote_con(establishments))

# The state comes from the IBGE code. A few establishments carry a `uf` that
# disagrees with their municipality code, which would split a municipality.
states <- utils::read.csv(
  system.file("municipios_ibge.csv", package = "empresasbr", mustWork = TRUE),
  colClasses = "character"
)
states <- unique(states[c("municipio_ibge", "uf")])

# Write -------------------------------------------------------------------

municipal <- municipal |>
  dplyr::left_join(states, by = "municipio_ibge") |>
  dplyr::rename(municipio = municipio_descricao) |>
  dplyr::mutate(dplyr::across(
    c(ativos, matrizes_ativas, abertos_12m),
    as.integer
  )) |>
  dplyr::select(
    uf,
    municipio_ibge,
    municipio,
    ativos,
    matrizes_ativas,
    abertos_12m
  ) |>
  dplyr::arrange(uf, municipio)

utils::write.csv(municipal, output, row.names = FALSE, fileEncoding = "UTF-8")

cli::cli_alert_success(
  "Wrote {nrow(municipal)} municipalit{?y/ies} to {.path {output}}."
)
