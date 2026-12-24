#' Connect to built CNPJ Parquet files
#'
#' Opens a DuckDB connection with one view per table in the selected month's
#' manifest. Views read the Parquet files when queried; they do not copy data
#' into DuckDB. A local build needs only its `parquet` directory and manifest,
#' not the source ZIP files. For remote data, `base_url` points to a directory
#' containing `<month>/parquet/manifest.csv` and the paths listed in it.
#'
#' Keep the connection open while using lazy tables, then call
#' [DBI::dbDisconnect()] when finished. Remote reads use DuckDB's `httpfs`
#' extension and require an HTTP server that supports byte-range requests.
#'
#' @param month A month in `YYYY-MM` format. `"latest"` selects the most recent
#'   locally built month; remote reads require an explicit month.
#' @param dir Root directory used by [cnpj_build()]. `NULL` uses the same
#'   default as [cnpj_download()].
#' @param base_url Optional HTTP(S) URL of a published build root. When given,
#'   `dir` is not used.
#'
#' @return A DuckDB DBI connection with views for the tables in the manifest.
#' @export
#' @examplesIf interactive()
#' con <- cnpj_connect()
#' dplyr::tbl(con, "empresas")
#' DBI::dbDisconnect(con)
cnpj_connect <- function(month = "latest", dir = NULL, base_url = NULL) {
  files <- cnpj_query_files(month, dir, base_url)
  return(cnpj_connect_files(files))
}

cnpj_connect_files <- function(files) {
  con <- DBI::dbConnect(suppressMessages(duckdb::duckdb()))
  ready <- FALSE
  on.exit(if (!ready) DBI::dbDisconnect(con, shutdown = TRUE))

  for (table in unique(files$table)) {
    paths <- files$path[files$table == table]
    quoted <- as.character(DBI::dbQuoteString(con, paths))
    sql <- paste0(
      "CREATE VIEW ",
      DBI::dbQuoteIdentifier(con, table),
      " AS SELECT * FROM read_parquet([",
      paste(quoted, collapse = ", "),
      "])"
    )
    DBI::dbExecute(con, sql)
  }
  ready <- TRUE
  return(con)
}

#' Query a CNPJ table lazily
#'
#' Returns a lazy `dplyr` table over the selected month's Parquet files. Use
#' `dplyr` verbs to filter or select columns, then `dplyr::collect()` to read
#' the result. To query several tables on one connection, call [cnpj_connect()]
#' and then `dplyr::tbl(con, "table")` for each table. Disconnect that connection
#' after collecting the results. The table returned by `cnpj_tbl()` holds its
#' own connection open. Disconnect it after collecting the results with
#' `DBI::dbDisconnect(dbplyr::remote_con(query))`. That connection also holds
#' the month's lookup tables, which [cnpj_add_labels()] uses.
#'
#' @param table One CNPJ table name. See [cnpj_download()] for the table names.
#' @inheritParams cnpj_connect
#'
#' @return A lazy `tbl_sql`.
#' @export
#' @examplesIf interactive()
#' query <- cnpj_tbl("estabelecimentos")
#' query |>
#'   dplyr::filter(uf == "SP") |>
#'   utils::head(10) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(dbplyr::remote_con(query))
cnpj_tbl <- function(table, month = "latest", dir = NULL, base_url = NULL) {
  table <- cnpj_check_tables(table)
  if (length(table) != 1L) {
    cli::cli_abort("{.arg table} must name one CNPJ table.")
  }
  files <- cnpj_query_files(month, dir, base_url)
  con <- cnpj_connect_tables(files, table)
  ready <- FALSE
  on.exit(if (!ready) DBI::dbDisconnect(con, shutdown = TRUE))
  view <- as.character(DBI::dbQuoteIdentifier(con, table))
  result <- dplyr::tbl(con, dbplyr::sql(paste("SELECT * FROM", view)))
  ready <- TRUE
  return(result)
}

cnpj_lookup_tables <- c(
  "cnaes",
  "motivos",
  "municipios",
  "naturezas",
  "paises",
  "qualificacoes"
)

# Connects to the selected tables plus the small lookup tables, so that
# cnpj_add_labels() works on lazy tables from cnpj_tbl().
cnpj_connect_tables <- function(files, tables, call = parent.frame()) {
  missing <- setdiff(tables, files$table)
  if (length(missing) > 0L) {
    cli::cli_abort(
      "Table{?s} {.val {missing}} {?is/are} not in the manifest for this month.",
      call = call
    )
  }
  keep <- files$table %in% c(tables, cnpj_lookup_tables)
  return(cnpj_connect_files(files[keep, , drop = FALSE]))
}

cnpj_query_files <- function(month, dir = NULL, base_url = NULL) {
  if (
    !is.character(month) ||
      length(month) != 1L ||
      is.na(month) ||
      !(month == "latest" || grepl(empresasbr_source$month_pattern, month))
  ) {
    cli::cli_abort(
      "{.arg month} must be {.val latest} or a single month in {.val YYYY-MM} format."
    )
  }
  if (!is.null(base_url)) {
    if (
      !is.character(base_url) ||
        length(base_url) != 1L ||
        is.na(base_url) ||
        !grepl("^https?://[^/?#]+(/[^?#]*)?$", base_url)
    ) {
      cli::cli_abort("{.arg base_url} must be an HTTP(S) URL.")
    }
    if (month == "latest") {
      cli::cli_abort(
        "Remote queries need an explicit month in {.val YYYY-MM} format."
      )
    }
    parquet_dir <- paste0(sub("/+$", "", base_url), "/", month, "/parquet")
    manifest <- cnpj_read_remote_manifest(paste0(parquet_dir, "/manifest.csv"))
  } else {
    dir <- cnpj_check_dir(dir)
    if (month == "latest") {
      months <- list.files(dir, pattern = empresasbr_source$month_pattern)
      months <- months[file.exists(file.path(
        dir,
        months,
        "parquet",
        "manifest.csv"
      ))]
      if (length(months) == 0L) {
        cli::cli_abort("No built month was found in {.path {dir}}.")
      }
      month <- max(months)
    }
    parquet_dir <- file.path(dir, month, "parquet")
    if (!file.exists(file.path(parquet_dir, "manifest.csv"))) {
      cli::cli_abort(
        "No Parquet manifest for {.val {month}} in {.path {parquet_dir}}."
      )
    }
    manifest <- tryCatch(
      utils::read.csv(file.path(parquet_dir, "manifest.csv")),
      error = function(err) {
        cli::cli_abort(
          "The Parquet manifest for {.val {month}} is invalid.",
          parent = err
        )
      }
    )
  }

  required <- c("month", "table", "parquet_file")
  if (
    !all(required %in% names(manifest)) ||
      nrow(manifest) == 0L ||
      anyNA(manifest[, required]) ||
      any(manifest$month != month) ||
      !all(manifest$table %in% cnpj_check_tables(NULL))
  ) {
    cli::cli_abort("The Parquet manifest for {.val {month}} is invalid.")
  }
  safe <- grepl("^[a-z0-9_/-]+[.]parquet$", manifest$parquet_file) &
    !grepl("..", manifest$parquet_file, fixed = TRUE) &
    startsWith(manifest$parquet_file, paste0(manifest$table, "/"))
  if (!all(safe)) {
    cli::cli_abort("The Parquet manifest has unsafe file paths.")
  }
  if (anyDuplicated(manifest$parquet_file)) {
    cli::cli_abort("The Parquet manifest lists a file more than once.")
  }
  if (is.null(base_url)) {
    paths <- file.path(parquet_dir, manifest$parquet_file)
    if (!all(file.exists(paths))) {
      cli::cli_abort(
        "The Parquet manifest lists missing files in {.path {parquet_dir}}."
      )
    }
  } else {
    paths <- paste0(parquet_dir, "/", manifest$parquet_file)
  }
  return(data.frame(table = manifest$table, path = paths))
}

cnpj_read_remote_manifest <- function(url) {
  response <- tryCatch(
    httr2::request(url) |>
      httr2::req_timeout(30) |>
      httr2::req_retry(max_tries = 3) |>
      httr2::req_perform(),
    error = function(err) {
      cli::cli_abort(
        "Could not read the remote Parquet manifest at {.url {url}}.",
        parent = err
      )
    }
  )
  return(tryCatch(
    utils::read.csv(text = httr2::resp_body_string(response)),
    error = function(err) {
      cli::cli_abort(
        "The remote Parquet manifest is not valid CSV.",
        parent = err
      )
    }
  ))
}
