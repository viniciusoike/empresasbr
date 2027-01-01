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
#' [DBI::dbDisconnect()] when finished. Remote reads require an HTTP server that
#' supports byte-range requests.
#'
#' @section Remote reads and the httpfs extension:
#' DuckDB, the database engine behind the duckdb package, reads files over
#' HTTP(S) with an add-on called `httpfs`. The first remote read downloads it
#' from `extensions.duckdb.org`, a few megabytes, and later reads use the
#' installed copy. An update of duckdb needs a new download.
#'
#' The extension goes to the directory `~/.duckdb` if it exists. On Windows, this
#' is `.duckdb` in your user profile folder, such as `C:/Users/<name>/.duckdb`.
#' Otherwise it goes to a temporary directory, and each R session downloads the
#' extension again. To keep it, create the directory. The help topic
#' `duckdb_storage` of the duckdb package lists the other ways to set the
#' location.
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
#'   default as [cnpj_download()]. A relative path is resolved when the
#'   connection is created, so a later `setwd()` does not change what queries
#'   read.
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
#' @examples
#' # `cnpj_example()` is a small sample. Leave out `dir` to read your own build.
#' con <- cnpj_connect(dir = cnpj_example())
#' DBI::dbListTables(con)
#' dplyr::tbl(con, "estabelecimentos") |>
#'   dplyr::count(uf, sort = TRUE) |>
#'   utils::head(5) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(con)
cnpj_connect <- function(
  month = "latest",
  dir = NULL,
  base_url = NULL,
  ecf = NULL
) {
  files <- cnpj_query_files(month, dir, base_url)
  ecf <- cnpj_ecf_snapshot(ecf, dir, base_url)
  if (!is.null(ecf)) {
    files <- rbind(
      files,
      cnpj_query_files(ecf, dir, base_url, source = "ecf", arg = "ecf")
    )
  }

  incomplete <- unique(files$table[files$incomplete])
  if (length(incomplete) > 0L) {
    hint <- if (is.null(base_url)) cnpj_finish_hint(files, incomplete, dir)
    build <- if (is.null(base_url)) "local build" else "published build"
    if (all(files$incomplete)) {
      cli::cli_abort(c(
        "No table is complete in the {build} for {.val {unique(files$month)}}.",
        i = hint
      ))
    }
    cli::cli_warn(c(
      "Left out {.val {incomplete}}, because {?its/their} {build} is incomplete.",
      i = hint
    ))
  }
  return(cnpj_connect_files(files[!files$incomplete, , drop = FALSE]))
}

# The snapshot to open for the `ecf` argument, or `NULL` for none. Local builds
# open the most recent one by default.
cnpj_ecf_snapshot <- function(ecf, dir, base_url) {
  if (is.null(ecf) && is.null(base_url)) {
    root <- cnpj_source_root("ecf", cnpj_check_dir(dir))
    if (length(cnpj_local_months(root, "parquet/manifest.csv")) > 0L) {
      return("latest")
    }
  }
  return(ecf)
}

# The advice to finish incomplete tables of a local build. Monthly and ECF tables
# need separate cnpj_build() calls.
cnpj_finish_hint <- function(files, tables, dir) {
  calls <- vapply(
    cnpj_table_sources(tables),
    function(tables) {
      month <- files$month[match(tables[[1]], files$table)]
      return(paste0(
        "cnpj_build(month = ",
        deparse1(month),
        ", tables = ",
        deparse1(tables),
        ")"
      ))
    },
    character(1)
  )
  same_dir <- if (!is.null(dir)) " with the same {.arg dir}"
  return(cli::format_inline(paste0(
    "Run {.code {unname(calls)}}",
    same_dir,
    " to finish the build."
  )))
}

# Creates a DuckDB driver. In an interactive session, duckdb() asks to create
# `~/.duckdb` for extensions and secrets, unless the folder exists or the user
# chose another one. Builds and local queries use neither, so this function
# takes the temporary folder instead of asking.
cnpj_duckdb <- function() {
  shared_home <- if (cnpj_duckdb_is_temporary()) FALSE
  return(suppressMessages(duckdb::duckdb(shared_home = shared_home)))
}

cnpj_duckdb_is_temporary <- function() {
  return(all(duckdb::duckdb_storage_status()$source == "session"))
}

cnpj_connect_files <- function(files, call = parent.frame()) {
  con <- DBI::dbConnect(cnpj_duckdb())
  ready <- FALSE
  on.exit(if (!ready) DBI::dbDisconnect(con, shutdown = TRUE))
  cnpj_create_views(con, files, call = call)
  ready <- TRUE
  return(con)
}

# Creates one view per table of `files` on the connection.
cnpj_create_views <- function(con, files, call = parent.frame()) {
  remote <- grepl("^https?://", files$path)
  if (any(remote)) {
    cnpj_load_httpfs(con, call = call)
  }
  sources <- files$path
  sources[!remote] <- cnpj_escape_paths(
    con,
    files$path[!remote],
    files$shown[!remote],
    call = call
  )
  for (table in unique(files$table)) {
    paths <- sources[files$table == table]
    quoted <- as.character(DBI::dbQuoteString(con, paths))
    # By default, a folder named `ano=2026` in the path adds a column `ano`.
    sql <- paste0(
      "CREATE VIEW ",
      DBI::dbQuoteIdentifier(con, table),
      " AS SELECT * FROM read_parquet([",
      paste(quoted, collapse = ", "),
      "], hive_partitioning = false)"
    )
    DBI::dbExecute(con, sql)
  }
  return(invisible(con))
}

# Escapes the local paths that have glob characters. `paths` must come from
# normalizePath() with `/` as the separator.
cnpj_escape_paths <- function(con, paths, shown, call = parent.frame()) {
  for (i in grep("[*?[]", paths)) {
    paths[[i]] <- cnpj_escape_path(con, paths[[i]], shown[[i]], call = call)
  }
  return(paths)
}

# read_parquet() expands `*`, `?` and `[`, so a folder named `data[1]` would
# select `data1`. In brackets, each character matches only itself. This fails if
# the path also has a backslash or if DuckDB cannot list a folder, and DuckDB
# then reads the escaped path as a name. So the function asks DuckDB which file
# it finds, and stops if it is not `path`. The error names the path as `shown`.
cnpj_escape_path <- function(con, path, shown, call = parent.frame()) {
  escaped <- gsub("([*?[])", "[\\1]", path)
  # Versions before 2.0 do not expand the first folder of an absolute path.
  escaped <- sub("^/([^/])", "/./\\1", escaped)
  sql <- paste0("SELECT file FROM glob(", DBI::dbQuoteString(con, escaped), ")")
  found <- tryCatch(
    DBI::dbGetQuery(con, sql)$file,
    error = function(err) character()
  )
  found <- normalizePath(found, winslash = "/", mustWork = FALSE)
  if (!identical(found, path)) {
    cli::cli_abort(
      c(
        "DuckDB cannot read {.path {shown}}.",
        i = if (!grepl("[*?[]", shown)) "The full path is {.path {path}}.",
        i = "DuckDB uses {.code *}, {.code ?} and {.code [} as wildcards, and here it cannot read them as part of a name.",
        i = "Rename or move the folder."
      ),
      class = "empresasbr_unreadable_path",
      call = call
    )
  }
  return(escaped)
}

# DuckDB reads HTTP(S) files with its httpfs extension. LOAD fails if the
# extension is not installed yet, and INSTALL downloads it.
cnpj_load_httpfs <- function(con, call = parent.frame()) {
  loaded <- tryCatch(
    {
      DBI::dbExecute(con, "LOAD httpfs")
      TRUE
    },
    error = function(err) FALSE
  )
  if (loaded) {
    return(invisible(con))
  }
  cli::cli_inform(c(
    i = "Installing DuckDB's httpfs extension, which remote reads need.",
    i = if (cnpj_duckdb_is_temporary()) {
      "It goes to a temporary folder. See {.help empresasbr::cnpj_connect} to keep it between sessions."
    }
  ))
  tryCatch(
    {
      DBI::dbExecute(con, "INSTALL httpfs")
      DBI::dbExecute(con, "LOAD httpfs")
    },
    error = function(err) {
      cli::cli_abort(
        c(
          "Remote reads need DuckDB's httpfs extension, which could not be installed or loaded.",
          i = "If the download failed, check the internet connection and the access to {.url extensions.duckdb.org}."
        ),
        parent = err,
        call = call
      )
    }
  )
  return(invisible(con))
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
#' @examples
#' # `cnpj_example()` is a small sample. Leave out `dir` to read your own build.
#' query <- cnpj_tbl("estabelecimentos", dir = cnpj_example())
#' query |>
#'   dplyr::filter(uf == "SP", nome_fantasia != "") |>
#'   dplyr::select(cnpj_basico, nome_fantasia, cnae_fiscal) |>
#'   utils::head(5) |>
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
    hint <- if (is.null(base_url)) cnpj_finish_hint(files, incomplete, dir)
    month <- files$month[[1]]
    cli::cli_abort(
      c(
        "{cli::qty(incomplete)}Table{?s} {.val {incomplete}} {?is/are} incomplete in the {build} for {.val {month}}.",
        i = hint
      ),
      call = call
    )
  }
  keep <- files$table %in% c(tables, cnpj_lookup_tables) & !files$incomplete
  return(cnpj_connect_files(files[keep, , drop = FALSE], call = call))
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
  # Older manifests lack `table_complete`, so their tables count as complete.
  stopped <- manifest$table[manifest$table_complete %in% FALSE]
  incomplete <- manifest$table %in% stopped
  if (is.null(base_url)) {
    paths <- file.path(parquet_dir, manifest$parquet_file)
    # No query reads an incomplete table, so its files may be missing.
    if (!all(file.exists(paths[!incomplete]))) {
      cli::cli_abort(
        "The Parquet manifest lists missing files in {.path {parquet_dir}}."
      )
    }
    # Views keep the resolved paths, so they read the same files if the working
    # directory or a link changes. These paths also have the names as they are
    # on disk, which DuckDB needs to match an escaped path.
    shown <- paths
    paths[!incomplete] <- normalizePath(
      paths[!incomplete],
      winslash = "/",
      mustWork = TRUE
    )
  } else {
    paths <- paste0(parquet_dir, "/", manifest$parquet_file)
    shown <- paths
  }
  return(data.frame(
    month = manifest$month,
    table = manifest$table,
    path = paths,
    shown = shown,
    incomplete = incomplete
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
