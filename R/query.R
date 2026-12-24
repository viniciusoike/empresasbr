#' Connect to built CNPJ Parquet files
#'
#' Opens a DuckDB connection with one view per complete table in the selected
#' month's manifest. Views read the Parquet files when queried; they do not copy
#' data into DuckDB. A local build needs only its `parquet` directory and
#' manifest, not the source ZIP files. For remote data, `base_url` points to a
#' directory containing `<month>/parquet/manifest.csv` and the paths listed in
#' it.
#'
#' Keep the connection open while using lazy tables, then call
#' [DBI::dbDisconnect()] when finished. Remote reads use DuckDB's `httpfs`
#' extension and require an HTTP server that supports byte-range requests.
#'
#' @section Incomplete tables:
#' A table is incomplete if its build stopped before the last file. The
#' connection leaves out incomplete tables, and a warning names them. For a
#' local build, the warning also gives the [cnpj_build()] call that finishes
#' them. The function stops if no table is complete. Builds made before the
#' manifest had the `table_complete` column open without this check.
#'
#' @section ECF snapshots:
#' `regime_tributario` and `imunes_isentas` are not monthly. [cnpj_build()]
#' writes them to `<dir>/ecf/<YYYY-MM>/parquet/`, where `<YYYY-MM>` is the
#' snapshot described in [cnpj_download()]. The `ecf` argument selects the
#' snapshot to open next to the month. A snapshot can hold one of the tables or
#' both. A published build has the same layout, with the snapshot in
#' `<base_url>/ecf/<YYYY-MM>/parquet/`.
#'
#' @param month A month in `YYYY-MM` format. `"latest"` selects the most recent
#'   locally built month; remote reads require an explicit month.
#' @param dir Root directory used by [cnpj_build()]. `NULL` uses the same
#'   default as [cnpj_download()].
#' @param base_url Optional HTTP(S) URL of a published build root. When given,
#'   `dir` is not used.
#' @param ecf ECF snapshot to open with the month, in `YYYY-MM` format. For
#'   local builds, `NULL` opens the most recent snapshot if there is one, and
#'   `"latest"` stops if there is none. For remote builds, `NULL` opens no
#'   snapshot, and `"latest"` is not accepted.
#'
#' @return A DuckDB DBI connection with views for the complete tables in the
#'   manifest of the month and in the manifest of the ECF snapshot.
#' @export
#' @examplesIf interactive()
#' con <- cnpj_connect()
#' dplyr::tbl(con, "empresas")
#' DBI::dbDisconnect(con)
cnpj_connect <- function(
  month = "latest",
  dir = NULL,
  base_url = NULL,
  ecf = NULL
) {
  files <- cnpj_query_files(month, dir, base_url)
  if (is.null(ecf) && is.null(base_url)) {
    root <- cnpj_source_root("ecf", cnpj_check_dir(dir))
    if (length(cnpj_local_months(root, "parquet/manifest.csv")) > 0L) {
      ecf <- "latest"
    }
  }
  if (!is.null(ecf)) {
    files <- rbind(
      files,
      cnpj_query_files(ecf, dir, base_url, source = "ecf", arg = "ecf")
    )
  }

  incomplete <- unique(files$table[files$incomplete])
  if (length(incomplete) > 0L) {
    calls <- cnpj_finish_calls(files, incomplete, dir)
    hint <- c(
      i = if (is.null(base_url)) {
        "Run {.code {calls}} to finish the build{?s}."
      }
    )
    build <- if (is.null(base_url)) "local build" else "published build"
    if (all(files$incomplete)) {
      cli::cli_abort(c(
        "No table is complete in the {build} for {.val {unique(files$month)}}.",
        hint
      ))
    }
    cli::cli_warn(c(
      "Left out {.val {incomplete}}, because {?its/their} {build} is incomplete.",
      hint
    ))
  }
  return(cnpj_connect_files(files[!files$incomplete, , drop = FALSE]))
}

# The cnpj_build() calls that finish incomplete tables of a local build, one per
# source. `dir` is the value that the user gave.
cnpj_finish_calls <- function(files, tables, dir) {
  dir_arg <- ""
  if (!is.null(dir)) {
    # cli wraps messages at spaces, which would put a line break inside the path.
    path <- gsub(" ", "\\x20", deparse1(dir), fixed = TRUE)
    dir_arg <- paste0(", dir = ", path)
  }
  calls <- vapply(
    cnpj_table_sources(tables),
    function(tables) {
      month <- deparse1(files$month[match(tables[[1]], files$table)])
      tables <- deparse1(tables)
      return(paste0(
        "cnpj_build(month = ",
        month,
        ", tables = ",
        tables,
        dir_arg,
        ")"
      ))
    },
    character(1)
  )
  return(unname(calls))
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
#' The function stops if the build of `table` did not finish. For a local build,
#' the error gives the [cnpj_build()] call that finishes it. `"latest"` does not
#' fall back to an older month. If a lookup table is incomplete, the connection
#' leaves it out.
#'
#' @param table One CNPJ table name. See [cnpj_download()] for the table names.
#' @param month A month in `YYYY-MM` format, or an ECF snapshot for
#'   `regime_tributario` and `imunes_isentas`. `"latest"` selects the most
#'   recent local build of the table's source. Remote reads require an explicit
#'   value.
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
  source <- names(cnpj_table_sources(table))
  files <- cnpj_query_files(month, dir, base_url, source = source)
  con <- cnpj_connect_tables(files, table, dir, base_url)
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
# cnpj_add_labels() works on lazy tables from cnpj_tbl(). Stops if a selected
# table is incomplete, and leaves out the other incomplete tables.
cnpj_connect_tables <- function(
  files,
  tables,
  dir,
  base_url,
  call = parent.frame()
) {
  missing <- setdiff(tables, files$table)
  if (length(missing) > 0L) {
    cli::cli_abort(
      "Table{?s} {.val {missing}} {?is/are} not in the manifest for this month.",
      call = call
    )
  }
  incomplete <- intersect(tables, files$table[files$incomplete])
  if (length(incomplete) > 0L) {
    build <- if (is.null(base_url)) "local build" else "published build"
    calls <- cnpj_finish_calls(files, incomplete, dir)
    month <- files$month[[1]]
    cli::cli_abort(
      c(
        "{cli::qty(incomplete)}Table{?s} {.val {incomplete}} {?is/are} incomplete in the {build} for {.val {month}}.",
        i = if (is.null(base_url)) {
          "Run {.code {calls}} to finish the build."
        }
      ),
      call = call
    )
  }
  keep <- files$table %in% c(tables, cnpj_lookup_tables) & !files$incomplete
  return(cnpj_connect_files(files[keep, , drop = FALSE]))
}

cnpj_query_files <- function(
  month,
  dir = NULL,
  base_url = NULL,
  source = "cnpj",
  arg = "month"
) {
  cnpj_check_month(month, arg = arg)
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
        "Remote queries need an explicit {cnpj_period(source)} in {.val YYYY-MM} format."
      )
    }
    root <- cnpj_source_root(source, sub("/+$", "", base_url))
    parquet_dir <- paste0(root, "/", month, "/parquet")
    manifest <- cnpj_read_remote_manifest(paste0(parquet_dir, "/manifest.csv"))
  } else {
    root <- cnpj_source_root(source, cnpj_check_dir(dir))
    if (month == "latest") {
      months <- cnpj_local_months(root, "parquet/manifest.csv")
      if (length(months) == 0L) {
        cli::cli_abort(
          "No built {cnpj_period(source)} was found in {.path {root}}."
        )
      }
      month <- max(months)
    }
    parquet_dir <- file.path(root, month, "parquet")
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
      !all(manifest$table %in% names(cnpj_source_config(source)$file_patterns))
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
  # Older manifests lack `table_complete`, so their tables count as complete.
  stopped <- manifest$table[manifest$table_complete %in% FALSE]
  return(data.frame(
    month = manifest$month,
    table = manifest$table,
    path = paths,
    incomplete = manifest$table %in% stopped
  ))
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
