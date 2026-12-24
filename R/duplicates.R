#' Rows that share a key
#'
#' Returns the rows whose key appears more than once in the selected month.
#' [cnpj_build()] drops exact copies and blank rows with a duplicated key, so
#' the remaining duplicates have conflicting values or come from different
#' source files. The build keeps every such row and warns about them; this
#' function shows them.
#'
#' The keys are `cnpj_basico` for `empresas` and `simples`; `cnpj_basico`,
#' `cnpj_ordem` and `cnpj_dv` for `estabelecimentos`; `ano`, `cnpj` and
#' `cnpj_da_scp` for `regime_tributario`; `cnpj`, `cod_scp`, `dt_ini` and
#' `dt_fin` for `imunes_isentas`; and `codigo` for the lookup tables.
#' `socios` has no key.
#'
#' @param table One CNPJ table with a key: any table except `socios`.
#' @inheritParams cnpj_tbl
#'
#' @return A lazy `tbl_sql` with the table's columns. Disconnect it after
#'   collecting the results with `DBI::dbDisconnect(dbplyr::remote_con(query))`.
#' @export
#' @examplesIf interactive()
#' query <- cnpj_duplicates("empresas")
#' dplyr::collect(query)
#' DBI::dbDisconnect(dbplyr::remote_con(query))
cnpj_duplicates <- function(
  table,
  month = "latest",
  dir = NULL,
  base_url = NULL
) {
  table <- cnpj_check_tables(table)
  if (length(table) != 1L) {
    cli::cli_abort("{.arg table} must name one CNPJ table.")
  }
  keys <- cnpj_keys[[table]]
  if (length(keys) == 0L) {
    cli::cli_abort(c(
      "{.val {table}} has no key, so it cannot have duplicated keys.",
      i = "The build drops its exact duplicate rows."
    ))
  }
  query <- cnpj_tbl(table, month = month, dir = dir, base_url = base_url)
  con <- dbplyr::remote_con(query)
  sql <- paste0(
    "SELECT * FROM ",
    DBI::dbQuoteIdentifier(con, table),
    " QUALIFY count(*) OVER (PARTITION BY ",
    paste(DBI::dbQuoteIdentifier(con, keys), collapse = ", "),
    ") > 1"
  )
  return(dplyr::tbl(con, dbplyr::sql(sql)))
}
