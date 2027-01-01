#' Add the 14-digit CNPJ
#'
#' Adds a `cnpj` column that concatenates `cnpj_basico`, `cnpj_ordem` and
#' `cnpj_dv`, placed after `cnpj_dv`. The column is character and keeps the
#' leading zeros. It is `NA` if any of the three parts is `NA`.
#'
#' The function stops if `x` already has a `cnpj` column.
#'
#' @param x A lazy table from [cnpj_tbl()] or [cnpj_connect()] with the columns
#'   `cnpj_basico`, `cnpj_ordem` and `cnpj_dv`.
#'
#' @return A lazy table with the added column.
#' @export
#' @examples
#' query <- cnpj_tbl("estabelecimentos", dir = cnpj_example())
#' query |>
#'   cnpj_add_cnpj() |>
#'   dplyr::select(cnpj_basico, cnpj_ordem, cnpj_dv, cnpj) |>
#'   utils::head(5) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(dbplyr::remote_con(query))
cnpj_add_cnpj <- function(x) {
  cnpj_check_lazy(x, c("cnpj_basico", "cnpj_ordem", "cnpj_dv"))
  cnpj_new_columns(x, "cnpj")
  # paste0() becomes CONCAT_WS in DuckDB, which skips missing values.
  x <- x |>
    dplyr::mutate(
      cnpj = dplyr::if_else(
        is.na(.data$cnpj_basico) |
          is.na(.data$cnpj_ordem) |
          is.na(.data$cnpj_dv),
        NA_character_,
        paste0(.data$cnpj_basico, .data$cnpj_ordem, .data$cnpj_dv)
      )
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
#' The function stops if `x` already has a `municipio_ibge` column.
#'
#' @param x A lazy table from [cnpj_tbl()] or [cnpj_connect()] with a
#'   `municipio` column.
#'
#' @return A lazy table with the added column.
#' @export
#' @examples
#' query <- cnpj_tbl("estabelecimentos", dir = cnpj_example())
#' query |>
#'   dplyr::filter(uf == "AC") |>
#'   cnpj_add_ibge() |>
#'   dplyr::count(municipio, municipio_ibge, sort = TRUE) |>
#'   utils::head(3) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(dbplyr::remote_con(query))
cnpj_add_ibge <- function(x) {
  cnpj_check_lazy(x, "municipio")
  cnpj_new_columns(x, "municipio_ibge")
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
#' The labelled columns are `cnae_fiscal`, `cnae_secundaria` from
#' [cnpj_cnaes_secundarias()], `natureza_juridica`,
#' `motivo_situacao_cadastral`, `pais`, `municipio`,
#' `qualificacao_responsavel`, `qualificacao_socio`,
#' `qualificacao_representante_legal`, `situacao_cadastral`, `matriz_filial`
#' and `porte_empresa`. For example, `cnae_secundaria` gets its label in
#' `cnae_secundaria_descricao`.
#'
#' The function never changes a label that `x` already has. It adds the labels
#' that are missing, and stops if there are none to add.
#'
#' @section Country codes:
#' The source writes some country codes without their leading zeros. A `pais` of
#' one or two digits gets the label of the code with three digits, so `23` gets
#' the label of `023`. Empty values, `0` and `00` get `NA`. The `pais` column
#' itself does not change.
#'
#' @section Repeated codes:
#' The labels never change the number of rows of `x`. The function stops if a
#' lookup table that it needs has a code in more than one row, and the error
#' names the table and the code. To add the other labels, remove the column with
#' that code from `x` first.
#'
#' @param x A lazy table from [cnpj_tbl()] or [cnpj_connect()]. Its connection
#'   must hold the lookup tables of the labels to add.
#'
#' @return A lazy table with the added columns.
#' @export
#' @examples
#' query <- cnpj_tbl("estabelecimentos", dir = cnpj_example())
#' query |>
#'   cnpj_add_labels() |>
#'   dplyr::count(
#'     situacao_cadastral,
#'     situacao_cadastral_descricao,
#'     sort = TRUE
#'   ) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(dbplyr::remote_con(query))
cnpj_add_labels <- function(x) {
  cnpj_check_lazy(x)
  return(cnpj_join_labels(x))
}

# Does the work of cnpj_add_labels(). `call` is the function that the errors
# name.
cnpj_join_labels <- function(x, call = parent.frame()) {
  columns <- intersect(names(cnpj_label_sources), colnames(x))
  if (length(columns) == 0L) {
    cli::cli_abort("{.arg x} has no column with labels.", call = call)
  }
  labels <- stats::setNames(columns, paste0(columns, "_descricao"))
  labels <- labels[cnpj_new_columns(x, names(labels), call = call)]

  con <- dbplyr::remote_con(x)
  tables <- setdiff(unique(cnpj_label_sources[labels]), "codes")
  cnpj_check_lookups(con, tables, call = call)
  codes_name <- "empresasbr_codes"
  if (!DBI::dbExistsTable(con, codes_name)) {
    path <- system.file("codes.csv", package = "empresasbr", mustWork = TRUE)
    codes <- utils::read.csv(path, colClasses = "character", encoding = "UTF-8")
    DBI::dbWriteTable(con, codes_name, codes, temporary = TRUE)
  }

  for (label in names(labels)) {
    column <- labels[[label]]
    source <- cnpj_label_sources[[column]]
    if (source == "codes") {
      lookup <- dplyr::tbl(con, codes_name) |>
        dplyr::filter(.data$column == !!column) |>
        dplyr::select(codigo = "code", descricao = "label")
    } else {
      lookup <- dplyr::tbl(con, source)
    }
    if (column == "pais") {
      # A numeric `pais` already matches codes without their leading zeros, so
      # the short codes would repeat rows. Drop `000`, so that 0 gets no label.
      pais <- dplyr::pull(utils::head(x, 0L), "pais")
      lookup <- if (is.numeric(pais)) {
        dplyr::filter(lookup, .data$codigo != "000")
      } else {
        cnpj_short_countries(lookup)
      }
    }
    lookup <- lookup |>
      dplyr::select(dplyr::all_of(stats::setNames(
        c("codigo", "descricao"),
        c(column, label)
      )))
    x <- x |>
      dplyr::left_join(lookup, by = column) |>
      dplyr::relocate(dplyr::all_of(label), .after = dplyr::all_of(column))
  }
  return(x)
}

# Checks that the lookup `tables` are on the connection and have one row per
# code, so that the labels cannot repeat rows.
cnpj_check_lookups <- function(con, tables, call = parent.frame()) {
  missing <- cnpj_missing_tables(con, tables)
  if (length(missing) > 0L) {
    cli::cli_abort(
      c(
        "Lookup table{?s} {.val {missing}} {?is/are} not on the connection of {.arg x}.",
        i = "Build {cli::qty(missing)}{?it/them} with {.fn cnpj_build}, then create {.arg x} with {.fn cnpj_tbl} or {.fn cnpj_connect}."
      ),
      call = call
    )
  }

  repeated <- lapply(stats::setNames(tables, tables), function(table) {
    codes <- dplyr::tbl(con, table) |>
      dplyr::filter(!is.na(.data$codigo)) |>
      dplyr::count(.data$codigo) |>
      dplyr::filter(.data$n > 1L) |>
      dplyr::pull("codigo")
    return(sort(codes))
  })
  repeated <- repeated[lengths(repeated) > 0L]
  if (length(repeated) > 0L) {
    details <- vapply(
      names(repeated),
      function(table) {
        codes <- repeated[[table]]
        return(cli::format_inline(
          "Table {.val {table}} has {cli::qty(codes)}code{?s} {.val {codes}} in more than one row."
        ))
      },
      character(1)
    )
    cli::cli_abort(
      c(
        "Labels need lookup tables with one row per code.",
        # A template per detail, because cli would run code in the lookup data.
        stats::setNames(
          paste0("{details[[", seq_along(details), "]]}"),
          rep("x", length(details))
        )
      ),
      call = call
    )
  }
  return(invisible(tables))
}

# The source drops the leading zeros of some countries in `pais`. Adds the short
# forms of each code to the lookup table, such as `23` for `023`, and `05` and
# `5` for `005`. This keeps an equality join on the large table. `000` has no
# short form, because `0`, `00` and empty values are not countries. Short codes
# of the lookup table itself are dropped, so no code can repeat.
cnpj_short_countries <- function(lookup) {
  full <- dplyr::filter(lookup, !grepl("^[0-9]{0,2}$", .data$codigo))
  two_digits <- lookup |>
    dplyr::filter(grepl("^0[0-9]{2}$", .data$codigo), .data$codigo != "000") |>
    dplyr::mutate(codigo = substr(.data$codigo, 2L, 3L))
  one_digit <- lookup |>
    dplyr::filter(grepl("^00[1-9]$", .data$codigo)) |>
    dplyr::mutate(codigo = substr(.data$codigo, 3L, 3L))
  result <- full |>
    dplyr::union_all(two_digits) |>
    dplyr::union_all(one_digit)
  return(result)
}

cnpj_label_sources <- c(
  matriz_filial = "codes",
  situacao_cadastral = "codes",
  motivo_situacao_cadastral = "motivos",
  pais = "paises",
  cnae_fiscal = "cnaes",
  cnae_secundaria = "cnaes",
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
#' The function never changes an option that `x` already has. If `x` has one of
#' the two columns, it adds the other. If `x` has both, it stops.
#'
#' @param x A lazy table from [cnpj_connect()] or [cnpj_estabelecimentos_full()]
#'   with a `cnpj_basico` column. Its connection must have the `simples` table.
#'   [cnpj_tbl()] opens one table only, so its connection does not have it.
#'
#' @return A lazy table with the added columns.
#' @export
#' @examples
#' con <- cnpj_connect(dir = cnpj_example())
#' dplyr::tbl(con, "empresas") |>
#'   cnpj_add_simples() |>
#'   dplyr::count(opcao_simples, opcao_mei, sort = TRUE) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(con)
cnpj_add_simples <- function(x) {
  columns <- cnpj_check_company(x, c("opcao_simples", "opcao_mei"), "simples")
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
#' The function stops if `x` already has a `regime_tributario` column. To add
#' the regimes of two years, rename the first column before the second call.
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
#' @param x A lazy table from [cnpj_connect()] or [cnpj_estabelecimentos_full()]
#'   with a `cnpj_basico` column. Its connection must have the
#'   `regime_tributario` and `imunes_isentas` tables. [cnpj_tbl()] opens one table only, so its connection does not have both.
#' @param ano The year of the returns, as one whole number.
#'
#' @return A lazy table with the added column.
#' @export
#' @examples
#' con <- cnpj_connect(dir = cnpj_example())
#' dplyr::tbl(con, "empresas") |>
#'   cnpj_add_regime(2024) |>
#'   dplyr::count(regime_tributario, sort = TRUE) |>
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
    # `cnpj` has punctuation, as in 00.000.000/0000-00. Use only the digits and
    # letters, which CNPJs can have since July 2026, so a change of punctuation
    # at the source does not break the join.
    dplyr::mutate(
      cnpj_basico = dbplyr::sql(
        "substr(regexp_replace(cnpj, '[^0-9A-Za-z]', '', 'g'), 1, 8)"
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
# Returns the columns to add.
cnpj_check_company <- function(x, columns, tables, call = parent.frame()) {
  cnpj_check_lazy(x, "cnpj_basico", call = call)
  columns <- cnpj_new_columns(x, columns, call = call)
  missing <- cnpj_missing_tables(dbplyr::remote_con(x), tables)
  if (length(missing) > 0L) {
    ecf <- names(cnpj_table_sources(missing)) == "ecf"
    cli::cli_abort(
      c(
        "Table{?s} {.val {missing}} {?is/are} not on the connection of {.arg x}.",
        i = "Build {cli::qty(missing)}{?it/them} with {.fn cnpj_build}, then create {.arg x} from {.fn cnpj_connect} or {.fn cnpj_estabelecimentos_full}.",
        i = "{.fn cnpj_tbl} opens one table only.",
        i = if (ecf) {
          "With {.arg base_url}, {.fn cnpj_connect} and {.fn cnpj_estabelecimentos_full} open the ECF tables only if {.arg ecf} names their snapshot."
        }
      ),
      call = call
    )
  }
  return(columns)
}

#' List secondary CNAEs as a long table
#'
#' Splits the comma-separated `cnae_fiscal_secundaria` column into one row per
#' establishment and secondary CNAE. Establishments without secondary CNAEs do
#' not appear in the result. [cnpj_add_labels()] adds the label of each code as
#' `cnae_secundaria_descricao`.
#'
#' @param x A lazy table of `estabelecimentos` from [cnpj_tbl()] or
#'   [cnpj_connect()], or the result of [cnpj_estabelecimentos_full()]. Filter it
#'   first to split only the rows you need.
#'
#' @return A lazy table with the columns `cnpj_basico`, `cnpj_ordem`,
#'   `cnpj_dv` and `cnae_secundaria`.
#' @export
#' @examples
#' query <- cnpj_tbl("estabelecimentos", dir = cnpj_example())
#' query |>
#'   dplyr::filter(uf == "AC") |>
#'   cnpj_cnaes_secundarias() |>
#'   dplyr::count(cnae_secundaria) |>
#'   cnpj_add_labels() |>
#'   dplyr::arrange(dplyr::desc(n), cnae_secundaria) |>
#'   utils::head(5) |>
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
#' The function needs `estabelecimentos`, `empresas` and all the lookup tables of
#' the month. It stops if one of them is missing or its build did not finish. It
#' also stops if a lookup table has a code in more than one row, because the
#' labels would repeat establishments. The error names the table and the code.
#'
#' [cnpj_add_simples()] and [cnpj_add_regime()] also work on the result, if the
#' tables that they need are built. The tax regime comes from the ECF snapshot
#' that `ecf` selects. Without these tables, or with an incomplete build of them,
#' the function still returns the establishments.
#'
#' The table holds its own connection open. Disconnect it after collecting the
#' results with `DBI::dbDisconnect(dbplyr::remote_con(query))`.
#'
#' @inheritParams cnpj_connect
#'
#' @return A lazy `tbl_sql`.
#' @export
#' @examples
#' # `cnpj_example()` is a small sample. Leave out `dir` to read your own build.
#' query <- cnpj_estabelecimentos_full(dir = cnpj_example())
#' query |>
#'   dplyr::filter(
#'     municipio_descricao == "SENA MADUREIRA",
#'     situacao_cadastral == "02"
#'   ) |>
#'   dplyr::select(cnpj, razao_social, municipio_descricao) |>
#'   dplyr::arrange(cnpj) |>
#'   dplyr::collect()
#'
#' # Add the Simples option and the tax regime of 2024.
#' query |>
#'   cnpj_add_simples() |>
#'   cnpj_add_regime(2024) |>
#'   dplyr::count(opcao_simples, regime_tributario) |>
#'   dplyr::arrange(dplyr::desc(n)) |>
#'   utils::head(5) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(dbplyr::remote_con(query))
cnpj_estabelecimentos_full <- function(
  month = "latest",
  dir = NULL,
  base_url = NULL,
  ecf = NULL
) {
  files <- cnpj_query_files(month, dir, base_url)
  # The labels need the lookup tables, so an incomplete one stops the query.
  tables <- c(
    "estabelecimentos",
    "empresas",
    intersect(cnpj_lookup_tables, files$table)
  )
  con <- cnpj_connect_tables(files, tables, dir, base_url)
  ready <- FALSE
  on.exit(if (!ready) DBI::dbDisconnect(con, shutdown = TRUE))
  missing <- setdiff(cnpj_lookup_tables, files$table)
  if (length(missing) > 0L) {
    build <- if (is.null(base_url)) "local build" else "published build"
    month <- files$month[[1]]
    wanted <- data.frame(month = month, table = missing)
    cli::cli_abort(c(
      "{cli::qty(missing)}Lookup table{?s} {.val {missing}} {?is/are} not in the {build} for {.val {month}}.",
      i = if (is.null(base_url)) cnpj_finish_hint(wanted, missing, dir)
    ))
  }
  cnpj_open_company_tables(con, files, dir, base_url, ecf)
  result <- dplyr::tbl(con, "estabelecimentos") |>
    dplyr::left_join(dplyr::tbl(con, "empresas"), by = "cnpj_basico") |>
    cnpj_add_cnpj() |>
    cnpj_add_ibge() |>
    cnpj_join_labels()
  ready <- TRUE
  return(result)
}

# Adds the tables of cnpj_add_simples() and cnpj_add_regime() to the connection
# of cnpj_estabelecimentos_full(), which does not need them. So it leaves out
# the ones that are missing, incomplete or damaged, and stops only for a
# snapshot that the user names in `ecf`.
cnpj_open_company_tables <- function(
  con,
  files,
  dir,
  base_url,
  ecf,
  call = parent.frame()
) {
  open <- function(files) {
    return(cnpj_create_views(
      con,
      files[!files$incomplete, , drop = FALSE],
      call = call
    ))
  }
  open_or_warn <- function(code, tables) {
    return(tryCatch(code, error = function(err) {
      # The other lines of a DuckDB error show the SQL of the view.
      reason <- strsplit(conditionMessage(err), "\n", fixed = TRUE)[[1]][[1]]
      cli::cli_warn(
        c(
          "Left out {.val {tables}}, because the files could not be read.",
          x = "{reason}",
          i = if (is.null(base_url)) {
            "Run {.fn cnpj_build} for {cli::qty(tables)}{?this table/these tables} to replace the damaged files."
          }
        ),
        call = call
      )
      return(NULL)
    }))
  }

  open_or_warn(open(files[files$table == "simples", , drop = FALSE]), "simples")

  snapshot <- cnpj_ecf_snapshot(ecf, dir, base_url)
  if (is.null(snapshot)) {
    return(invisible(con))
  }
  read_ecf <- function() {
    return(cnpj_query_files(
      snapshot,
      dir,
      base_url,
      source = "ecf",
      arg = "ecf"
    ))
  }
  if (!is.null(ecf)) {
    open(read_ecf())
    return(invisible(con))
  }
  # One table at a time, so that a damaged table does not leave out the other.
  ecf_files <- open_or_warn(
    read_ecf(),
    c("regime_tributario", "imunes_isentas")
  )
  for (table in unique(ecf_files$table)) {
    open_or_warn(
      open(ecf_files[ecf_files$table == table, , drop = FALSE]),
      table
    )
  }
  return(invisible(con))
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

# Returns the `columns` that `x` does not have yet. Stops if it has them all, so
# that no helper changes a column of `x`.
cnpj_new_columns <- function(x, columns, call = parent.frame()) {
  new <- setdiff(columns, colnames(x))
  if (length(new) == 0L) {
    cli::cli_abort(
      "{.arg x} already has the column{?s} {.field {columns}}.",
      call = call
    )
  }
  return(new)
}

cnpj_missing_tables <- function(con, tables) {
  exists <- vapply(tables, DBI::dbExistsTable, logical(1), conn = con)
  return(tables[!exists])
}
