#' Build Parquet files for a month
#'
#' Converts the downloaded ZIP files of one month to Zstandard Parquet, one
#' Parquet file per source archive. Each archive is checked with `unzip -t`,
#' then its CSV is streamed out of the ZIP, converted to UTF-8 in a temporary
#' file and written to Parquet. The temporary file is deleted before the next
#' archive starts. ZIP files are kept.
#'
#' The conversion keeps the source columns and values. It fixes only the
#' encoding, column types, invalid dates (which become `NA`) and decimal
#' commas, and it drops NUL bytes, which some text fields use as padding.
#' Identifiers stay as character.
#'
#' Within each source file, rows that share a key lose two kinds of duplicate:
#' exact copies, and blank rows when the key also has a complete row. A row is
#' blank when every column outside the key is empty, zero or `NA`. Rows with
#' the same key and different values are kept. `socios` has no key, so only
#' its exact copies are dropped.
#'
#' Parquet files are written to `<dir>/<month>/parquet/<table>/`, next to a
#' `manifest.csv` with the source file, row count, number of invalid dates
#' and NUL bytes, dropped rows, and the MD5 checksum of each Parquet file. Files already in
#' the manifest are skipped when their size and checksum match and their
#' source metadata is unchanged. Rebuilds keep the previous Parquet file
#' until its replacement is ready. After the build, the function reports
#' rows per table and the share of invalid dates, and warns about empty
#' files and duplicated keys. [cnpj_duplicates()] returns those rows.
#'
#' @param month A month in `YYYY-MM` format, or `"latest"` for the most recent
#'   month downloaded to `dir`.
#' @param tables One or more tables to build. See [cnpj_download()] for the
#'   table names.
#' @param dir Root directory used by [cnpj_download()]. `NULL` uses the same
#'   default as [cnpj_download()].
#' @param overwrite If `TRUE`, rebuild Parquet files that already exist.
#'
#' @return Invisibly, the manifest rows for the selected tables: a data frame
#'   with the columns `month`, `table`, `source_file`, `source_bytes`,
#'   `parquet_file` (relative to the Parquet directory), `parquet_bytes`,
#'   `rows`, `invalid_dates`, `nul_bytes`, `duplicate_rows`, `blank_rows`
#'   and `md5`.
#' @export
#' @examplesIf interactive()
#' cnpj_download(tables = "cnaes")
#' cnpj_build(tables = "cnaes")
cnpj_build <- function(
  month = "latest",
  tables = NULL,
  dir = NULL,
  overwrite = FALSE
) {
  cnpj_require_tables(tables)
  tables <- cnpj_check_tables(tables)
  dir <- cnpj_check_dir(dir)
  if (!isTRUE(overwrite) && !isFALSE(overwrite)) {
    cli::cli_abort("{.arg overwrite} must be {.code TRUE} or {.code FALSE}.")
  }
  month <- cnpj_local_month(month, dir, tables)
  month_dir <- file.path(dir, month)
  files <- cnpj_local_files(month_dir, tables)
  files$parquet_file <- file.path(
    files$table,
    paste0(tolower(sub("[.]zip$", "", files$file)), ".parquet")
  )

  parquet_dir <- file.path(month_dir, "parquet")
  tmp_root <- file.path(parquet_dir, ".tmp")
  dir.create(tmp_root, recursive = TRUE, showWarnings = FALSE)
  tmp_dir <- tempfile(tmpdir = tmp_root)
  dir.create(tmp_dir, showWarnings = FALSE)
  keep_tmp <- FALSE
  con <- NULL
  on.exit({
    if (!is.null(con)) {
      DBI::dbDisconnect(con, shutdown = TRUE)
    }
    if (!keep_tmp) {
      unlink(tmp_dir, recursive = TRUE)
    }
    if (
      dir.exists(tmp_root) &&
        !length(list.files(tmp_root, all.files = TRUE, no.. = TRUE))
    ) {
      unlink(tmp_root, recursive = TRUE)
    }
  })
  # The build uses no extensions or secrets, so DuckDB's notice about where
  # it stores them does not apply.
  con <- DBI::dbConnect(
    suppressMessages(duckdb::duckdb()),
    config = list(temp_directory = file.path(tmp_dir, "duckdb"))
  )

  manifest <- cnpj_read_manifest(parquet_dir)
  recorded <- manifest[match(files$parquet_file, manifest$parquet_file), ]
  paths <- file.path(parquet_dir, files$parquet_file)
  built <- !overwrite &
    !is.na(recorded$parquet_file) &
    recorded$month == month &
    recorded$table == files$table &
    recorded$source_file == files$file &
    recorded$source_bytes == files$size &
    file.exists(paths) &
    recorded$parquet_bytes == cnpj_file_size(paths) &
    !is.na(recorded$duplicate_rows) &
    !is.na(recorded$blank_rows)
  built[is.na(built)] <- FALSE
  built[built] <- !is.na(recorded$md5[built]) &
    unname(tools::md5sum(paths[built])) == recorded$md5[built]
  built[is.na(built)] <- FALSE
  if (any(built)) {
    cli::cli_alert_info("Skipping {sum(built)} file{?s} already built.")
  }
  todo <- which(!built)
  for (k in seq_along(todo)) {
    file <- files[todo[[k]], , drop = FALSE]
    cli::cli_alert_info(
      "Converting {.file {file$file}} ({k} of {length(todo)})."
    )
    built_file <- cnpj_build_file(
      file,
      month,
      month_dir,
      parquet_dir,
      tmp_dir,
      con
    )
    row <- built_file$row
    output <- file.path(parquet_dir, row$parquet_file)
    previous <- tempfile(tmpdir = tmp_dir, fileext = ".parquet")
    has_previous <- file.exists(output)
    restore_previous <- function() {
      if (!has_previous) {
        return(TRUE)
      }
      return(file.rename(previous, output) || file.copy(previous, output))
    }
    if (has_previous && !file.rename(output, previous)) {
      cli::cli_abort(
        "Could not preserve the existing Parquet file: {.path {output}}."
      )
    }
    if (!file.rename(built_file$path, output)) {
      if (!restore_previous()) {
        keep_tmp <- TRUE
        cli::cli_abort(
          c(
            "Could not publish the Parquet file or restore its previous version.",
            i = "The previous file remains at {.path {previous}}."
          )
        )
      }
      cli::cli_abort("Could not publish the Parquet file: {.path {output}}.")
    }
    manifest <- rbind(
      manifest[manifest$parquet_file != row$parquet_file, , drop = FALSE],
      row
    )
    tryCatch(
      cnpj_write_manifest(manifest, parquet_dir, month_dir),
      error = function(error) {
        unlink(output)
        if (!restore_previous()) {
          keep_tmp <<- TRUE
          cli::cli_abort(
            c(
              "Could not publish the manifest or restore the previous Parquet file.",
              i = "The previous file remains at {.path {previous}}."
            ),
            parent = error
          )
        }
        stop(error)
      }
    )
    unlink(previous)
  }

  manifest <- manifest[
    !manifest$table %in% tables | manifest$parquet_file %in% files$parquet_file,
    ,
    drop = FALSE
  ]
  cnpj_write_manifest(manifest, parquet_dir, month_dir)

  result <- manifest[match(files$parquet_file, manifest$parquet_file), ]
  rownames(result) <- NULL
  cnpj_report(result, manifest, parquet_dir, con)
  return(invisible(result))
}

cnpj_build_file <- function(file, month, month_dir, parquet_dir, tmp_dir, con) {
  output <- file.path(parquet_dir, file$parquet_file)
  dir.create(dirname(output), showWarnings = FALSE)
  partial <- tempfile(tmpdir = tmp_dir, fileext = ".parquet")
  ready <- FALSE
  on.exit(if (!ready) unlink(partial))
  zip <- file.path(month_dir, file$file)
  csv <- unz(zip, cnpj_zip_entry(zip))
  metrics <- cnpj_convert_csv(csv, partial, file$table, con, tmpdir = tmp_dir)
  md5 <- unname(tools::md5sum(partial))
  row <- data.frame(
    month = month,
    table = file$table,
    source_file = file$file,
    source_bytes = file$size,
    parquet_file = file$parquet_file,
    parquet_bytes = metrics$parquet_bytes,
    rows = metrics$rows,
    invalid_dates = metrics$invalid_dates,
    nul_bytes = metrics$nul_bytes,
    duplicate_rows = metrics$duplicate_rows,
    blank_rows = metrics$blank_rows,
    md5 = md5
  )
  ready <- TRUE
  return(list(row = row, path = partial))
}

cnpj_local_month <- function(month, dir, tables, call = parent.frame()) {
  if (
    !is.character(month) ||
      length(month) != 1L ||
      is.na(month) ||
      !(month == "latest" || grepl(empresasbr_source$month_pattern, month))
  ) {
    cli::cli_abort(
      "{.arg month} must be {.val latest} or a single month in {.val YYYY-MM} format.",
      call = call
    )
  }
  if (month == "latest") {
    months <- list.files(dir, pattern = empresasbr_source$month_pattern)
    months <- months[file.exists(file.path(dir, months, "files.csv"))]
    if (length(months) == 0L) {
      cli::cli_abort(
        c(
          "No downloaded months in {.path {dir}}.",
          i = "Run {.fn cnpj_download} first."
        ),
        call = call
      )
    }
    return(max(months))
  }
  if (!file.exists(file.path(dir, month, "files.csv"))) {
    cli::cli_abort(
      c(
        "Month {.val {month}} has not been downloaded to {.path {dir}}.",
        i = "Run {.code cnpj_download(month = \"{month}\", tables = {deparse1(tables)})} first."
      ),
      call = call
    )
  }
  return(month)
}

cnpj_local_files <- function(month_dir, tables, call = parent.frame()) {
  month <- basename(month_dir)
  files <- utils::read.csv(
    file.path(month_dir, "files.csv"),
    colClasses = c(table = "character", file = "character", size = "numeric")
  )
  files <- files[files$table %in% tables, , drop = FALSE]
  missing <- setdiff(tables, files$table)
  if (length(missing) > 0L) {
    cli::cli_abort(
      c(
        "The {month} listing has no files for {.val {missing}}.",
        i = "Run {.code cnpj_download(month = \"{month}\", tables = {deparse1(missing)})} to update the listing and download them."
      ),
      call = call
    )
  }
  incomplete <- cnpj_file_size(file.path(month_dir, files$file)) != files$size
  if (any(incomplete)) {
    retry <- unique(files$table[incomplete])
    cli::cli_abort(
      c(
        "{sum(incomplete)} file{?s} {?is/are} missing or incomplete: {.file {files$file[incomplete]}}.",
        i = "Run {.code cnpj_download(month = \"{month}\", tables = {deparse1(retry)})} to finish the download."
      ),
      call = call
    )
  }
  rownames(files) <- NULL
  return(files)
}

cnpj_manifest_columns <- c(
  month = "character",
  table = "character",
  source_file = "character",
  source_bytes = "numeric",
  parquet_file = "character",
  parquet_bytes = "numeric",
  rows = "numeric",
  invalid_dates = "numeric",
  nul_bytes = "numeric",
  duplicate_rows = "numeric",
  blank_rows = "numeric",
  md5 = "character"
)

cnpj_read_manifest <- function(parquet_dir) {
  path <- file.path(parquet_dir, "manifest.csv")
  if (!file.exists(path)) {
    empty <- lapply(cnpj_manifest_columns, vector)
    return(as.data.frame(empty))
  }
  manifest <- utils::read.csv(path, colClasses = "character")
  # Manifests from older builds lack some columns. Their files get NA counts
  # and are rebuilt.
  for (column in names(cnpj_manifest_columns)) {
    value <- manifest[[column]]
    if (is.null(value)) {
      value <- rep(NA, nrow(manifest))
    }
    manifest[[column]] <- if (cnpj_manifest_columns[[column]] == "numeric") {
      as.numeric(value)
    } else {
      as.character(value)
    }
  }
  return(manifest[, names(cnpj_manifest_columns), drop = FALSE])
}

cnpj_write_manifest <- function(manifest, parquet_dir, month_dir) {
  # Keep the source listing order so reruns produce the same file.
  listing <- utils::read.csv(file.path(month_dir, "files.csv"))$file
  manifest <- manifest[order(match(manifest$source_file, listing)), ]
  path <- file.path(parquet_dir, "manifest.csv")
  partial <- paste0(path, ".partial")
  on.exit(unlink(partial))
  utils::write.csv(manifest, partial, row.names = FALSE)
  if (!file.rename(partial, path)) {
    cli::cli_abort("Could not publish the manifest: {.path {path}}.")
  }
  return(invisible(path))
}

cnpj_report <- function(result, manifest, parquet_dir, con) {
  date_columns <- vapply(
    unique(result$table),
    function(table) sum(cnpj_schema(table)$cleaning == "invalid_date_to_null"),
    numeric(1)
  )
  summary <- vapply(
    unique(result$table),
    function(table) {
      rows <- result[result$table == table, , drop = FALSE]
      n_rows <- sum(rows$rows)
      text <- paste(
        cnpj_count(nrow(rows), "file"),
        cnpj_count(n_rows, "row"),
        sep = ", "
      )
      if (date_columns[[table]] > 0) {
        invalid <- sum(rows$invalid_dates)
        share <- invalid / max(n_rows * date_columns[[table]], 1)
        text <- paste0(
          text,
          ", ",
          cnpj_count(invalid, "invalid date"),
          sprintf(" (%.2f%% of date values)", 100 * share)
        )
      }
      return(text)
    },
    character(1)
  )
  cli::cli_alert_success(
    "Built {nrow(result)} Parquet file{?s} in {.path {parquet_dir}}."
  )
  cli::cli_dl(summary)

  nul <- result$nul_bytes > 0
  if (any(nul)) {
    cli::cli_alert_info(
      "Dropped {sum(result$nul_bytes)} NUL byte{?s} from {.file {result$source_file[nul]}}."
    )
  }
  dropped <- c(
    if (sum(result$duplicate_rows) > 0) {
      cnpj_count(sum(result$duplicate_rows), "exact duplicate row")
    },
    if (sum(result$blank_rows) > 0) {
      paste(
        cnpj_count(sum(result$blank_rows), "blank row"),
        "with a duplicated key"
      )
    }
  )
  if (length(dropped) > 0L) {
    files <- result$source_file[result$duplicate_rows + result$blank_rows > 0]
    cli::cli_alert_info("Dropped {dropped} from {.file {files}}.")
  }
  empty <- result$source_file[result$rows == 0]
  if (length(empty) > 0L) {
    cli::cli_warn(
      "{length(empty)} file{?s} {?has/have} no rows: {.file {empty}}."
    )
  }
  for (table in unique(result$table)) {
    keys <- cnpj_keys[[table]]
    if (length(keys) == 0L) {
      next
    }
    # Check every file of the table for the month, including earlier builds.
    paths <- file.path(
      parquet_dir,
      manifest$parquet_file[manifest$table == table]
    )
    sources <- paste(DBI::dbQuoteString(con, paths), collapse = ", ")
    key_list <- paste(DBI::dbQuoteIdentifier(con, keys), collapse = ", ")
    duplicated <- DBI::dbGetQuery(
      con,
      paste0(
        "SELECT count(*) AS n FROM (SELECT 1 FROM read_parquet([",
        sources,
        "]) GROUP BY ",
        key_list,
        " HAVING count(*) > 1)"
      )
    )$n
    if (duplicated > 0) {
      cli::cli_warn(c(
        "{.val {table}} has {duplicated} duplicated key{?s} ({.field {keys}}).",
        i = "Run {.code cnpj_duplicates(\"{table}\")} to see the rows."
      ))
    }
  }
  return(invisible(result))
}

cnpj_count <- function(n, noun) {
  return(paste(
    format(n, big.mark = ",", scientific = FALSE),
    if (n == 1) noun else paste0(noun, "s")
  ))
}
