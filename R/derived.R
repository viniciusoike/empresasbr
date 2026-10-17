#' Add the 14-digit CNPJ
#'
#' Adds a `cnpj` column that concatenates `cnpj_basico`, `cnpj_ordem` and
#' `cnpj_dv`, placed after `cnpj_dv`. The column is character and keeps the
#' leading zeros.
#'
#' @param x A lazy table from [cnpj_tbl()] or [cnpj_connect()] with the columns
#'   `cnpj_basico`, `cnpj_ordem` and `cnpj_dv`.
#'
#' @return A lazy table with the added column.
#' @export
#' @examplesIf interactive()
#' query <- cnpj_tbl("estabelecimentos")
#' query |>
#'   cnpj_add_cnpj() |>
#'   utils::head(10) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(dbplyr::remote_con(query))
cnpj_add_cnpj <- function(x) {
  cnpj_check_lazy(x, c("cnpj_basico", "cnpj_ordem", "cnpj_dv"))
  x <- x |>
    dplyr::mutate(
      cnpj = paste0(.data$cnpj_basico, .data$cnpj_ordem, .data$cnpj_dv)
    ) |>
    dplyr::relocate("cnpj", .after = "cnpj_dv")
  return(x)
}

#' Add IBGE municipality codes
#'
#' Adds a `municipio_ibge` column with the 7-digit IBGE code of the RFB
#' municipality code in `municipio`, placed after `municipio`. Codes without an
#' IBGE equivalent, such as `9707` (abroad), get `NA`.
#'
#' The crosswalk ships with the package. It comes from the Tesouro Nacional
#' list of SIAFI municipalities, whose codes the RFB uses, plus municipalities
#' created after that list was last updated.
#'
#' @param x A lazy table from [cnpj_tbl()] or [cnpj_connect()] with a
#'   `municipio` column.
#'
#' @return A lazy table with the added column.
#' @export
#' @examplesIf interactive()
#' query <- cnpj_tbl("estabelecimentos")
#' query |>
#'   cnpj_add_ibge() |>
#'   dplyr::count(municipio_ibge) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(dbplyr::remote_con(query))
cnpj_add_ibge <- function(x) {
  cnpj_check_lazy(x, "municipio")
  con <- dbplyr::remote_con(x)
  name <- "empresasbr_municipios_ibge"
  if (!DBI::dbExistsTable(con, name)) {
    DBI::dbWriteTable(con, name, cnpj_municipios_ibge(), temporary = TRUE)
  }
  crosswalk <- dplyr::tbl(con, name) |>
    dplyr::rename(municipio = "codigo")
  x <- x |>
    dplyr::left_join(crosswalk, by = "municipio") |>
    dplyr::relocate("municipio_ibge", .after = "municipio")
  return(x)
}

cnpj_municipios_ibge <- function() {
  path <- system.file(
    "municipios_ibge.csv",
    package = "empresasbr",
    mustWork = TRUE
  )
  crosswalk <- utils::read.csv(path, colClasses = "character")
  return(crosswalk[, c("codigo", "municipio_ibge")])
}

#' Add code labels
#'
#' Adds a `<column>_descricao` label after each coded column found in `x`.
#' Labels for CNAEs, legal natures, status reasons, countries, municipalities
#' and qualifications come from the lookup tables published with the same
#' month. Labels for `situacao_cadastral`, `matriz_filial` and `porte_empresa`
#' come from the RFB layout and ship with the package. Codes without a label
#' get `NA`.
#'
#' The labelled columns are `cnae_fiscal`, `natureza_juridica`,
#' `motivo_situacao_cadastral`, `pais`, `municipio`,
#' `qualificacao_responsavel`, `qualificacao_socio`,
#' `qualificacao_representante_legal`, `situacao_cadastral`, `matriz_filial`
#' and `porte_empresa`.
#'
#' @param x A lazy table from [cnpj_tbl()] or [cnpj_connect()]. Its connection
#'   must hold the lookup tables that the labels need.
#'
#' @return A lazy table with the added columns.
#' @export
#' @examplesIf interactive()
#' query <- cnpj_tbl("estabelecimentos")
#' query |>
#'   cnpj_add_labels() |>
#'   dplyr::count(situacao_cadastral_descricao) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(dbplyr::remote_con(query))
cnpj_add_labels <- function(x) {
  cnpj_check_lazy(x)
  columns <- names(cnpj_label_sources)
  columns <- columns[columns %in% colnames(x)]
  if (length(columns) == 0L) {
    cli::cli_abort("{.arg x} has no column with labels.")
  }

  con <- dbplyr::remote_con(x)
  lookups <- setdiff(unique(cnpj_label_sources[columns]), "codes")
  missing <- lookups[
    !vapply(lookups, DBI::dbExistsTable, logical(1), conn = con)
  ]
  if (length(missing) > 0L) {
    cli::cli_abort(c(
      "Lookup table{?s} {.val {missing}} {?is/are} not on the connection of {.arg x}.",
      i = "Use {.fn cnpj_tbl} or {.fn cnpj_connect} to create {.arg x}."
    ))
  }
  codes_name <- "empresasbr_codes"
  if (!DBI::dbExistsTable(con, codes_name)) {
    path <- system.file("codes.csv", package = "empresasbr", mustWork = TRUE)
    codes <- utils::read.csv(path, colClasses = "character", encoding = "UTF-8")
    DBI::dbWriteTable(con, codes_name, codes, temporary = TRUE)
  }

  for (column in columns) {
    label <- paste0(column, "_descricao")
    source <- cnpj_label_sources[[column]]
    if (source == "codes") {
      lookup <- dplyr::tbl(con, codes_name) |>
        dplyr::filter(.data$column == !!column) |>
        dplyr::select(dplyr::all_of(stats::setNames(
          c("code", "label"),
          c(column, label)
        )))
    } else {
      lookup <- dplyr::tbl(con, source) |>
        dplyr::select(dplyr::all_of(stats::setNames(
          c("codigo", "descricao"),
          c(column, label)
        )))
    }
    x <- x |>
      dplyr::left_join(lookup, by = column) |>
      dplyr::relocate(dplyr::all_of(label), .after = dplyr::all_of(column))
  }
  return(x)
}

cnpj_label_sources <- c(
  matriz_filial = "codes",
  situacao_cadastral = "codes",
  motivo_situacao_cadastral = "motivos",
  pais = "paises",
  cnae_fiscal = "cnaes",
  municipio = "municipios",
  natureza_juridica = "naturezas",
  qualificacao_responsavel = "qualificacoes",
  porte_empresa = "codes",
  qualificacao_socio = "qualificacoes",
  qualificacao_representante_legal = "qualificacoes"
)

#' List secondary CNAEs as a long table
#'
#' Splits the comma-separated `cnae_fiscal_secundaria` column into one row per
#' establishment and secondary CNAE. Establishments without secondary CNAEs do
#' not appear in the result.
#'
#' @param x A lazy table of `estabelecimentos` from [cnpj_tbl()] or
#'   [cnpj_connect()]. Filter it first to split only the rows you need.
#'
#' @return A lazy table with the columns `cnpj_basico`, `cnpj_ordem`,
#'   `cnpj_dv` and `cnae_secundaria`.
#' @export
#' @examplesIf interactive()
#' query <- cnpj_tbl("estabelecimentos")
#' query |>
#'   dplyr::filter(uf == "AC") |>
#'   cnpj_cnaes_secundarias() |>
#'   dplyr::count(cnae_secundaria, sort = TRUE) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(dbplyr::remote_con(query))
cnpj_cnaes_secundarias <- function(x) {
  columns <- c("cnpj_basico", "cnpj_ordem", "cnpj_dv", "cnae_fiscal_secundaria")
  cnpj_check_lazy(x, columns)
  con <- dbplyr::remote_con(x)
  inner <- dbplyr::sql_render(dplyr::select(x, dplyr::all_of(columns)))
  sql <- paste0(
    "SELECT * FROM (",
    "SELECT cnpj_basico, cnpj_ordem, cnpj_dv, ",
    "UNNEST(string_split(cnae_fiscal_secundaria, ',')) AS cnae_secundaria ",
    "FROM (",
    inner,
    ") AS estabelecimentos",
    ") AS cnaes WHERE cnae_secundaria <> ''"
  )
  return(dplyr::tbl(con, dbplyr::sql(sql)))
}

#' Query establishments with company data and labels
#'
#' Returns a lazy table of `estabelecimentos` joined with `empresas` by
#' `cnpj_basico`, with the 14-digit CNPJ ([cnpj_add_cnpj()]), the IBGE
#' municipality code ([cnpj_add_ibge()]) and code labels ([cnpj_add_labels()]).
#' Establishments without a company row keep `NA` in the company columns. A
#' `cnpj_basico` that appears more than once in `empresas` repeats its
#' establishments once per company row.
#'
#' The table holds its own connection open. Disconnect it after collecting the
#' results with `DBI::dbDisconnect(dbplyr::remote_con(query))`.
#'
#' @inheritParams cnpj_connect
#'
#' @return A lazy `tbl_sql`.
#' @export
#' @examplesIf interactive()
#' query <- cnpj_estabelecimentos_full()
#' query |>
#'   dplyr::filter(uf == "SP", situacao_cadastral == "02") |>
#'   dplyr::select(cnpj, razao_social, cnae_fiscal_descricao, municipio_ibge) |>
#'   utils::head(10) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(dbplyr::remote_con(query))
cnpj_estabelecimentos_full <- function(
  month = "latest",
  dir = NULL,
  base_url = NULL
) {
  files <- cnpj_query_files(month, dir, base_url)
  con <- cnpj_connect_tables(files, c("estabelecimentos", "empresas"))
  ready <- FALSE
  on.exit(if (!ready) DBI::dbDisconnect(con, shutdown = TRUE))
  result <- dplyr::tbl(con, "estabelecimentos") |>
    dplyr::left_join(dplyr::tbl(con, "empresas"), by = "cnpj_basico") |>
    cnpj_add_cnpj() |>
    cnpj_add_ibge() |>
    cnpj_add_labels()
  ready <- TRUE
  return(result)
}

cnpj_check_lazy <- function(x, columns = character(), call = parent.frame()) {
  if (!inherits(x, "tbl_lazy")) {
    cli::cli_abort(
      "{.arg x} must be a lazy table from {.fn cnpj_tbl} or {.fn cnpj_connect}.",
      call = call
    )
  }
  missing <- setdiff(columns, colnames(x))
  if (length(missing) > 0L) {
    cli::cli_abort(
      "{.arg x} is missing the column{?s} {.field {missing}}.",
      call = call
    )
  }
  return(invisible(x))
}
