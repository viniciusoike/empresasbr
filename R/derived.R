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

#' Add Simples Nacional and MEI options
#'
#' Adds `opcao_simples` and `opcao_mei` from the `simples` table of the same
#' month as the last columns. Both are `S` or `N`. Simples Nacional is the
#' simplified tax regime for small companies, and MEI is the regime for
#' individual microentrepreneurs. Companies that are not in `simples` get `NA`.
#'
#' The result has the same rows as `x`. All establishments of a company get the
#' values of the company. If `simples` has different values for a company, the
#' column has both, as `N; S`.
#'
#' @param x A lazy table from [cnpj_connect()] with a `cnpj_basico` column. Its
#'   connection must have the `simples` table. [cnpj_tbl()] opens one table
#'   only, so its connection does not have it.
#'
#' @return A lazy table with the added columns.
#' @export
#' @examplesIf interactive()
#' con <- cnpj_connect()
#' dplyr::tbl(con, "empresas") |>
#'   cnpj_add_simples() |>
#'   dplyr::count(opcao_simples, opcao_mei) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(con)
cnpj_add_simples <- function(x) {
  columns <- c("opcao_simples", "opcao_mei")
  cnpj_check_company(x, columns, "simples")
  # The options are S or N, so min() and max() find every value. They are much
  # faster than string_agg() on the whole table.
  options <- dplyr::tbl(dbplyr::remote_con(x), "simples") |>
    dplyr::group_by(.data$cnpj_basico) |>
    dplyr::summarise(dplyr::across(
      dplyr::all_of(columns),
      ~ dplyr::if_else(
        min(.x, na.rm = TRUE) == max(.x, na.rm = TRUE),
        min(.x, na.rm = TRUE),
        paste(min(.x, na.rm = TRUE), max(.x, na.rm = TRUE), sep = "; ")
      )
    ))
  return(dplyr::left_join(x, options, by = "cnpj_basico"))
}

#' Add the tax regime of a year
#'
#' Adds `regime_tributario`, the tax regime of each company in the year `ano`,
#' as the last column. The regime comes from the ECF, the annual income tax
#' return. The function reads the `regime_tributario` and `imunes_isentas`
#' tables.
#'
#' The value is per company and year. The result has the same rows as `x`, and
#' all establishments of a company get the same value. The function uses only
#' the returns that a company filed for itself. It ignores the returns of SCPs
#' (silent partnerships).
#'
#' Labels stay as the source writes them. Mixed regimes, such as
#' `LUCRO PRESUMIDO/REAL`, are labels of the source. If a company has several
#' labels in the year, the column has all of them in alphabetical order, such
#' as `ISENTO DO IRPJ; LUCRO PRESUMIDO`.
#'
#' @section Missing values:
#' Companies without a return of their own in `ano` get `NA`. Companies in
#' Simples Nacional do not file the ECF, so they usually get `NA`.
#' [cnpj_add_simples()] adds the Simples option as of the month on the
#' connection, which can differ from the option in `ano`.
#'
#' The source does not have every regime in every year. The table shows the years
#' in the source as of December 2026.
#'
#' | Regime | Years |
#' |---|---|
#' | Lucro real | 2016 to 2024 |
#' | Lucro arbitrado | 2016 to 2024 |
#' | Lucro presumido | 2019 to 2024 |
#' | Immune and exempt | 2015 to 2025 |
#'
#' The function reads the years in the tables when you call it. It warns if a
#' regime of other years is missing from `ano`, and stops if `ano` has no
#' returns. The warning does not cover mixed regimes.
#'
#' @param x A lazy table from [cnpj_connect()] with a `cnpj_basico` column. Its
#'   connection must have the `regime_tributario` and `imunes_isentas` tables.
#'   [cnpj_tbl()] opens one table only, so its connection does not have both.
#' @param ano The year of the returns, as one whole number.
#'
#' @return A lazy table with the added column.
#' @export
#' @examplesIf interactive()
#' con <- cnpj_connect()
#' dplyr::tbl(con, "empresas") |>
#'   cnpj_add_regime(2024) |>
#'   dplyr::count(regime_tributario) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(con)
cnpj_add_regime <- function(x, ano) {
  cnpj_check_company(
    x,
    "regime_tributario",
    c("regime_tributario", "imunes_isentas")
  )
  year <- if (is.numeric(ano)) suppressWarnings(as.integer(ano))
  if (length(year) != 1L || !isTRUE(year == ano)) {
    cli::cli_abort(
      "{.arg ano} must be one whole number, such as {.val {2024}}."
    )
  }

  con <- dbplyr::remote_con(x)
  lucro <- dplyr::tbl(con, "regime_tributario") |>
    dplyr::filter(.data$cnpj_da_scp == "0") |>
    dplyr::select("ano", "cnpj", regime_tributario = "forma_de_tributacao")
  imunes <- dplyr::tbl(con, "imunes_isentas") |>
    dplyr::filter(.data$cod_scp == "0") |>
    dplyr::select(
      ano = "f0000_ano",
      "cnpj",
      regime_tributario = "forma_trib"
    )
  returns <- dplyr::union_all(lucro, imunes)

  coverage <- returns |>
    dplyr::distinct(.data$ano, .data$regime_tributario) |>
    dplyr::collect()
  if (!year %in% coverage$ano) {
    cli::cli_abort(c(
      "The ECF tables have no returns for {year}.",
      i = "Available years: {sort(unique(coverage$ano))}."
    ))
  }
  single <- coverage[!grepl("/", coverage$regime_tributario, fixed = TRUE), ]
  missing <- setdiff(
    single$regime_tributario,
    single$regime_tributario[single$ano == year]
  )
  if (length(missing) > 0L) {
    cli::cli_warn(c(
      "The ECF tables have no returns with {.val {sort(missing)}} for {year}.",
      i = "Other years have {cli::qty(missing)}{?this regime/these regimes}. Companies in {?it/them} can have {.code NA} in {.field regime_tributario}."
    ))
  }

  regimes <- returns |>
    dplyr::filter(.data$ano == !!year) |>
    # `cnpj` has punctuation, as in 00.000.000/0000-00. Use the digits only, so
    # a change of format at the source does not break the join.
    dplyr::mutate(
      cnpj_basico = dbplyr::sql(
        "substr(regexp_replace(cnpj, '[^0-9]', '', 'g'), 1, 8)"
      )
    ) |>
    dplyr::group_by(.data$cnpj_basico) |>
    dplyr::summarise(
      regime_tributario = dbplyr::sql(
        "string_agg(DISTINCT regime_tributario, '; ' ORDER BY regime_tributario)"
      )
    )
  return(dplyr::left_join(x, regimes, by = "cnpj_basico"))
}

# Checks the input of the helpers that add `columns` by company from `tables`.
cnpj_check_company <- function(x, columns, tables, call = parent.frame()) {
  cnpj_check_lazy(x, "cnpj_basico", call = call)
  taken <- intersect(columns, colnames(x))
  if (length(taken) > 0L) {
    cli::cli_abort(
      "{.arg x} already has the column{?s} {.field {taken}}.",
      call = call
    )
  }
  con <- dbplyr::remote_con(x)
  missing <- tables[!vapply(tables, DBI::dbExistsTable, logical(1), conn = con)]
  if (length(missing) > 0L) {
    ecf <- names(cnpj_table_sources(missing)) == "ecf"
    cli::cli_abort(
      c(
        "Table{?s} {.val {missing}} {?is/are} not on the connection of {.arg x}.",
        i = "Build {cli::qty(missing)}{?it/them} with {.fn cnpj_build}, then create {.arg x} from {.fn cnpj_connect}.",
        i = "{.fn cnpj_tbl} opens one table only.",
        i = if (ecf) {
          "With {.arg base_url}, {.fn cnpj_connect} opens the ECF tables only if {.arg ecf} names their snapshot."
        }
      ),
      call = call
    )
  }
  return(invisible(x))
}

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
#' establishments once per company row. The function stops if the build of
#' `estabelecimentos`, `empresas` or a lookup table did not finish.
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
  # The labels need the lookup tables, so an incomplete one stops the query. If
  # one is not in the manifest, cnpj_add_labels() gives the error.
  tables <- c(
    "estabelecimentos",
    "empresas",
    intersect(cnpj_lookup_tables, files$table)
  )
  con <- cnpj_connect_tables(files, tables, dir, base_url)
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
