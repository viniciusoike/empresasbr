#' Rows that share a key
#'
#' Returns the rows whose key appears more than once in the selected month.
#' Within each ZIP file, [cnpj_build()] drops exact copies, and blank rows when
#' the key also has a row that is not blank. It keeps all other rows that share
#' a key and warns about them. This function shows them.
#'
#' Some of these rows have different values, and others can be identical. The
#' build compares copies as text, after it converts the encoding and drops NUL
#' bytes, and before it converts dates, numbers and CNAE codes. Identical rows
#' can therefore remain in two cases.
#'
#' * Their source text differed. For example, the dates `0`, `00000000` and
#'   empty in `simples` all become `NA`.
#' * They come from different ZIP files.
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
#' @examples
#' # `cnpj_example()` is a small sample. Leave out `dir` to read your own build.
#' query <- cnpj_duplicates("regime_tributario", dir = cnpj_example())
#' query |>
#'   dplyr::filter(ano == 2020) |>
#'   dplyr::select(ano, cnpj, forma_de_tributacao, quantidade_de_escrituracoes) |>
#'   dplyr::arrange(cnpj, forma_de_tributacao) |>
#'   dplyr::collect()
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
