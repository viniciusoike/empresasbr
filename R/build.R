#' Build Parquet files for a month
#'
#' Converts the downloaded ZIP files of one month or ECF snapshot to Zstandard
#' Parquet, one Parquet file per source archive. Each archive is checked with `unzip -t`,
#' then its CSV is streamed out of the ZIP, converted to UTF-8 in a temporary
#' file and written to Parquet. The temporary file is deleted before the next
#' archive starts. ZIP files are kept.
#'
#' The conversion keeps the source columns and values. It fixes only the
#' encoding, column types, invalid dates (which become `NA`), decimal commas and
#' CNAE codes that lost their leading zero in `imunes_isentas`, and it drops NUL
#' bytes, which some text fields use as padding. Identifiers stay as character.
#'
#' Within each ZIP file, rows that share a key lose two kinds of duplicate:
#' exact copies, and blank rows when the key also has a row that is not blank. A
#' row is blank when every column outside the key is empty, zero or `NA`. All
#' other rows that share a key are kept. `socios` has no key, so only its exact
#' copies are dropped.
#'
#' Copies are compared as text, after the encoding is converted and NUL bytes
#' are dropped, and before dates, numbers and CNAE codes are converted.
#' Identical rows can therefore remain, because their source text differed or
#' because they come from different ZIP files. For example, the dates `0`,
#' `00000000` and empty in `simples` all become `NA`.
#'
#' Parquet files are written to `<dir>/<month>/parquet/<table>/`, next to a
#' `manifest.csv` with the source file, row count, number of invalid dates and
#' NUL bytes, dropped rows, padded codes, and the MD5 checksum of each Parquet
#' file. Files already in the manifest are skipped when their size and checksum
#' match and their source ZIP is unchanged. A ZIP replaced by another of the
#' same size is converted again, because the CRC-32 of its CSV differs. Files
#' built before the manifest recorded the CRC-32 skip this comparison. Rebuilds
#' keep the previous Parquet file until its replacement is ready. After the
#' build, the function reports rows per table and the share of invalid dates,
#' and warns about empty files and duplicated keys. [cnpj_duplicates()] returns
#' those rows. If DuckDB cannot read the path of the Parquet files, a warning
#' names the tables whose keys were not checked.
#'
#' If a build stops after it converts some files of a table, `table_complete` is
#' `FALSE` in all manifest rows of that table, and queries do not read it. Call
#' `cnpj_build()` again to convert the remaining files and complete the table. If
#' a build stops before it converts any file of a table, the previous version
#' stays available.
#'
#' @section Simultaneous builds:
#' Only one build at a time can use the Parquet directory of a month or ECF
#' snapshot. If another R process is building there, `cnpj_build()` stops with an
#' error and changes nothing. Different months and snapshots can be built at the
#' same time, and queries work during a build. The build locks the file
#' `parquet/.lock`, which stays on disk and does not block later builds.
#'
#' A call for monthly and ECF tables runs two builds, one after the other. If the
#' second one stops, the first one stays complete.
#'
#' A build that is killed can leave its temporary files in a folder named
#' `parquet/.tmp/build-*`. The next build deletes these folders, unless `.tmp` is
#' a symbolic link. It deletes nothing else in `.tmp`. Files named
#' `previous-*.parquet` are previous versions that a build could not put back in
#' place. Other folders come from older versions of the package, and you can
#' delete them if you need no file in them.
#'
#' @section ECF snapshots:
#' `regime_tributario` and `imunes_isentas` are built from the ECF snapshot that
#' [cnpj_download()] stores in `<dir>/ecf/<YYYY-MM>/`. Their Parquet files and
#' manifest go to `<dir>/ecf/<YYYY-MM>/parquet/`. A ZIP can hold several CSV
#' files, and all of them go to the same Parquet file. The build stops if the
#' header of a CSV differs from the columns the package expects. Rows that
#' repeat a key in different ZIP files are kept.
#'
#' In `imunes_isentas`, a six-digit `cnae` gets a leading zero, and
#' `padded_codes` counts these values. Names keep the broken accents of the
#' source.
#'
#' @param month A month in `YYYY-MM` format, or `"latest"` for the most recent
#'   month downloaded to `dir`. For `regime_tributario` and `imunes_isentas`,
#'   `month` is a snapshot. Use `"latest"` to select them together with monthly
#'   tables.
#' @param tables One or more tables to build. See [cnpj_download()] for the
#'   table names.
#' @param dir Root directory used by [cnpj_download()]. `NULL` uses the same
#'   default as [cnpj_download()].
#' @param overwrite If `TRUE`, rebuild Parquet files that already exist.
#'
#' @return Invisibly, the manifest rows for the selected tables: a data frame
#'   with the columns `month`, `table`, `source_file`, `source_bytes`,
#'   `source_crc32`, `parquet_file` (relative to the Parquet directory),
#'   `parquet_bytes`, `rows`, `invalid_dates`, `nul_bytes`, `duplicate_rows`,
#'   `blank_rows`, `padded_codes`, `table_complete` and `md5`. `source_crc32` is
#'   the CRC-32 of the CSV in the ZIP, in hexadecimal. For a ZIP with several
#'   CSVs, it holds their values in the order of the ZIP, separated by spaces.
#'   `source_crc32` and `padded_codes` are `NA` for files built before these
#'   columns existed. `table_complete` is `TRUE` in the returned rows, because
#'   the build finished. For ECF files, `month` holds the snapshot.
#' @export
#' @examples
#' # Copy the source file of the sample to a temporary directory.
#' dir <- tempfile("cnpj")
#' month_dir <- file.path(dir, "2026-11")
#' dir.create(month_dir, recursive = TRUE)
#' sample_files <- file.path(
#'   cnpj_example(),
#'   "2026-11",
#'   c("Motivos.zip", "files.csv")
#' )
#' invisible(file.copy(sample_files, month_dir))
#'
#' manifest <- cnpj_build(month = "2026-11", tables = "motivos", dir = dir)
#' manifest[, c("month", "table", "parquet_file", "rows")]
#'
#' unlink(dir, recursive = TRUE)
cnpj_build <- function(
  month = "latest",
  tables = NULL,
  dir = NULL,
  overwrite = FALSE
) {
  cnpj_require_tables(tables)
  tables <- cnpj_check_tables(tables)
  dir <- cnpj_check_dir(dir)
  cnpj_check_not_example(dir)
  if (!isTRUE(overwrite) && !isFALSE(overwrite)) {
    cli::cli_abort("{.arg overwrite} must be {.code TRUE} or {.code FALSE}.")
  }
  sources <- cnpj_table_sources(tables, month)
  if (length(sources) > 1L) {
    manifests <- lapply(sources, function(tables) {
      return(cnpj_build(month, tables, dir, overwrite))
    })
    return(invisible(do.call(rbind, unname(manifests))))
  }
  source <- names(sources)
  month <- cnpj_local_month(month, dir, tables, source)
  month_dir <- file.path(cnpj_source_root(source, dir), month)
  files <- cnpj_local_files(month_dir, tables, source)
  files$parquet_file <- cnpj_parquet_file(files$table, files$file)

  parquet_dir <- file.path(month_dir, "parquet")
  dir.create(parquet_dir, showWarnings = FALSE)
  # The system releases the lock if the process dies, so the file can stay.
  lock <- cnpj_lock(parquet_dir)
  if (is.null(lock)) {
    cli::cli_abort(c(
      "Cannot build in {.path {parquet_dir}} because another build is using it.",
      i = "Try again when it finishes."
    ))
  }
  on.exit(filelock::unlock(lock))

  tmp_root <- file.path(parquet_dir, ".tmp")
  dir.create(tmp_root, showWarnings = FALSE)
  # With the lock held, the folders of other builds are from killed ones. If
  # `.tmp` is a symbolic link, they may belong to something else. unlink()
  # removes the links inside of them and does not follow them.
  if (!nzchar(Sys.readlink(tmp_root))) {
    killed <- list.files(tmp_root, "^build-", full.names = TRUE)
    unlink(killed, recursive = TRUE, expand = FALSE)
  }
  tmp_dir <- tempfile("build-", tmpdir = tmp_root)
  dir.create(tmp_dir, showWarnings = FALSE)
  con <- NULL
  # This runs before the lock is released.
  on.exit(
    {
      if (!is.null(con)) {
        DBI::dbDisconnect(con, shutdown = TRUE)
      }
      unlink(tmp_dir, recursive = TRUE)
      if (
        dir.exists(tmp_root) &&
          !length(list.files(tmp_root, all.files = TRUE, no.. = TRUE))
      ) {
        unlink(tmp_root, recursive = TRUE)
      }
    },
    add = TRUE,
    after = FALSE
  )
  # The build uses no extensions or secrets, so DuckDB's notice about where
  # it stores them does not apply.
  con <- DBI::dbConnect(
    suppressMessages(duckdb::duckdb()),
    config = list(temp_directory = file.path(tmp_dir, "duckdb"))
  )

  manifest <- cnpj_read_manifest(parquet_dir)
  built <- rep(FALSE, nrow(files))
  if (!overwrite) {
    built <- cnpj_is_built(files, manifest, month_dir, source)
  }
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
    # It is not in `tmp_dir`, so it stays if the build cannot put it back.
    previous <- tempfile("previous-", tmpdir = tmp_root, fileext = ".parquet")
    has_previous <- file.exists(output)
    restore_previous <- function() {
      if (!has_previous) {
        return(TRUE)
      }
      restored <- file.rename(previous, output) || file.copy(previous, output)
      if (restored) {
        unlink(previous)
      }
      return(restored)
    }
    if (has_previous && !file.rename(output, previous)) {
      cli::cli_abort(
        "Could not preserve the existing Parquet file: {.path {output}}."
      )
    }
    if (!file.rename(built_file$path, output)) {
      if (!restore_previous()) {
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
    # Every write leaves a correct manifest, in case the build stops. A table
    # with files still to convert is incomplete, and it loses the rows of their
    # previous versions, so that the next build converts them.
    waiting <- files[todo[-seq_len(k)], , drop = FALSE]
    manifest <- cnpj_update_tables(
      manifest,
      tables = file$table,
      done = setdiff(files$parquet_file, waiting$parquet_file),
      complete = !file$table %in% waiting$table
    )
    tryCatch(
      cnpj_write_manifest(manifest, parquet_dir, month_dir),
      error = function(error) {
        unlink(output)
        if (!restore_previous()) {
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

  manifest <- cnpj_update_tables(
    manifest,
    tables = tables,
    done = files$parquet_file,
    complete = TRUE
  )
  cnpj_write_manifest(manifest, parquet_dir, month_dir)

  result <- manifest[match(files$parquet_file, manifest$parquet_file), ]
  rownames(result) <- NULL
  cnpj_report(result, manifest, parquet_dir, con)
  return(invisible(result))
}

# The Parquet file of each ZIP, relative to the Parquet directory.
cnpj_parquet_file <- function(table, file) {
  return(file.path(
    table,
    paste0(tolower(sub("[.]zip$", "", file)), ".parquet")
  ))
}

# Whether the Parquet file of each ZIP is intact and was built from the same ZIP.
# cnpj_build() skips these files, and cnpj_cache_clear() can delete their ZIPs.
# It reads the whole Parquet files, for their checksums.
cnpj_is_built <- function(files, manifest, month_dir, source) {
  month <- basename(month_dir)
  parquet_dir <- file.path(month_dir, "parquet")
  recorded <- manifest[match(files$parquet_file, manifest$parquet_file), ]
  paths <- file.path(parquet_dir, files$parquet_file)
  built <- !is.na(recorded$parquet_file) &
    recorded$month == month &
    recorded$table == files$table &
    recorded$source_file == files$file &
    recorded$source_bytes == files$size &
    file.exists(paths) &
    recorded$parquet_bytes == cnpj_file_size(paths) &
    !is.na(recorded$duplicate_rows) &
    !is.na(recorded$blank_rows)
  if (!cnpj_source_config(source)$monthly) {
    # The source may replace a file with another of the same size. The time of
    # these ZIPs is that of the download.
    zips <- file.path(month_dir, files$file)
    built <- built & file.mtime(paths) > file.mtime(zips)
  }
  built[is.na(built)] <- FALSE
  # The size does not show that a ZIP was replaced by another of the same size.
  # Files from older builds have no CRC-32 to compare.
  compared <- which(built & !is.na(recorded$source_crc32))
  crc32 <- vapply(
    file.path(month_dir, files$file[compared]),
    cnpj_zip_crc32,
    character(1)
  )
  # A ZIP that cannot be read is converted, which reports the problem.
  built[compared] <- !is.na(crc32) & crc32 == recorded$source_crc32[compared]
  built[built] <- !is.na(recorded$md5[built]) &
    unname(tools::md5sum(paths[built])) == recorded$md5[built]
  built[is.na(built)] <- FALSE
  return(built)
}

# Locks a Parquet directory, or returns NULL if another process has the lock.
cnpj_lock <- function(parquet_dir) {
  # unlink() does not expand `~` when `expand = FALSE`.
  path <- path.expand(file.path(parquet_dir, ".lock"))
  # On Windows, a refused filelock::lock() (1.0.3) leaves the file open, and this
  # R session could not delete it any more. Windows does not delete a file that
  # another process holds, so trying to delete it shows whether it is locked.
  if (.Platform$OS.type == "windows") {
    unlink(path, expand = FALSE)
    if (file.exists(path)) {
      return(NULL)
    }
  }
  return(filelock::lock(path, timeout = 0))
}

# Sets `table_complete` for tables and keeps only their rows for the Parquet
# files in `done`. This drops files that left the source listing.
cnpj_update_tables <- function(manifest, tables, done, complete) {
  kept <- !manifest$table %in% tables | manifest$parquet_file %in% done
  manifest <- manifest[kept, , drop = FALSE]
  manifest$table_complete[manifest$table %in% tables] <- complete
  return(manifest)
}

cnpj_build_file <- function(file, month, month_dir, parquet_dir, tmp_dir, con) {
  output <- file.path(parquet_dir, file$parquet_file)
  dir.create(dirname(output), showWarnings = FALSE)
  partial <- tempfile(tmpdir = tmp_dir, fileext = ".parquet")
  ready <- FALSE
  on.exit(if (!ready) unlink(partial))
  zip <- file.path(month_dir, file$file)
  source <- cnpj_table_config(file$table)
  entries <- cnpj_zip_entry(zip, multiple = source$multiple_csvs)
  source_crc32 <- cnpj_zip_crc32(zip)
  if (is.na(source_crc32)) {
    cli::cli_abort("Could not read the CRC-32 of {.file {file$file}}.")
  }
  if (source$header) {
    cnpj_check_header(zip, entries, file$table, source$delimiter)
  }
  csvs <- lapply(entries, function(entry) unz(zip, entry))
  metrics <- cnpj_convert_csv(csvs, partial, file$table, con, tmpdir = tmp_dir)
  md5 <- unname(tools::md5sum(partial))
  row <- data.frame(
    month = month,
    table = file$table,
    source_file = file$file,
    source_bytes = file$size,
    source_crc32 = source_crc32,
    parquet_file = file$parquet_file,
    parquet_bytes = metrics$parquet_bytes,
    rows = metrics$rows,
    invalid_dates = metrics$invalid_dates,
    nul_bytes = metrics$nul_bytes,
    duplicate_rows = metrics$duplicate_rows,
    blank_rows = metrics$blank_rows,
    padded_codes = metrics$padded_codes,
    # cnpj_build() sets it to TRUE with the last file of the table.
    table_complete = FALSE,
    md5 = md5
  )
  ready <- TRUE
  return(list(row = row, path = partial))
}

# Months or snapshots in `root` that contain `file`.
cnpj_local_months <- function(root, file) {
  months <- list.files(root, pattern = empresasbr_source$month_pattern)
  return(months[file.exists(file.path(root, months, file))])
}

# The name of a period in messages.
cnpj_period <- function(source) {
  if (cnpj_source_config(source)$monthly) {
    return("month")
  }
  return(paste(toupper(source), "snapshot"))
}

# The advice to download tables again. The source keeps only the current files
# of a snapshot, so the call for those never names an older one.
cnpj_download_hint <- function(source, month, tables, purpose) {
  tables <- deparse1(tables)
  if (!cnpj_source_config(source)$monthly) {
    return(cli::format_inline(
      "Run {.code cnpj_download(tables = {tables})} to download the current snapshot."
    ))
  }
  return(cli::format_inline(
    "Run {.code cnpj_download(month = \"{month}\", tables = {tables})} {purpose}."
  ))
}

cnpj_local_month <- function(
  month,
  dir,
  tables,
  source = "cnpj",
  call = parent.frame()
) {
  cnpj_check_month(month, call = call)
  monthly <- cnpj_source_config(source)$monthly
  root <- cnpj_source_root(source, dir)
  if (month == "latest") {
    months <- cnpj_local_months(root, "files.csv")
    if (length(months) == 0L) {
      cli::cli_abort(
        c(
          "No downloaded {cnpj_period(source)}s in {.path {dir}}.",
          i = if (monthly) {
            "Run {.fn cnpj_download} first."
          } else {
            cnpj_download_hint(source, month, tables)
          }
        ),
        call = call
      )
    }
    return(max(months))
  }
  if (!file.exists(file.path(root, month, "files.csv"))) {
    cli::cli_abort(
      c(
        "{if (monthly) 'Month' else cnpj_period(source)} {.val {month}} has not been downloaded to {.path {dir}}.",
        i = cnpj_download_hint(source, month, tables, "first")
      ),
      call = call
    )
  }
  return(month)
}

cnpj_local_files <- function(
  month_dir,
  tables,
  source = "cnpj",
  call = parent.frame()
) {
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
        i = cnpj_download_hint(
          source,
          month,
          missing,
          "to update the listing and download them"
        )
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
        i = cnpj_download_hint(source, month, retry, "to finish the download")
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
  source_crc32 = "character",
  parquet_file = "character",
  parquet_bytes = "numeric",
  rows = "numeric",
  invalid_dates = "numeric",
  nul_bytes = "numeric",
  duplicate_rows = "numeric",
  blank_rows = "numeric",
  padded_codes = "numeric",
  table_complete = "logical",
  md5 = "character"
)

cnpj_read_manifest <- function(parquet_dir) {
  path <- file.path(parquet_dir, "manifest.csv")
  if (!file.exists(path)) {
    empty <- lapply(cnpj_manifest_columns, vector)
    return(as.data.frame(empty))
  }
  manifest <- utils::read.csv(path, colClasses = "character")
  # Manifests from older builds lack some columns. Their files get NA counts.
  # Files without duplicate or blank counts are rebuilt. A missing
  # `source_crc32`, `padded_codes` or `table_complete` causes no rebuild.
  for (column in names(cnpj_manifest_columns)) {
    value <- manifest[[column]]
    if (is.null(value)) {
      value <- rep(NA, nrow(manifest))
    }
    manifest[[column]] <- switch(
      cnpj_manifest_columns[[column]],
      numeric = as.numeric(value),
      logical = as.logical(value),
      character = as.character(value)
    )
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
    function(table) {
      return(sum(cnpj_schema(table)$cleaning %in% names(cnpj_date_rules)))
    },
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
  # Rows from older builds have no count.
  padded <- !is.na(result$padded_codes) & result$padded_codes > 0
  if (any(padded)) {
    codes <- cnpj_count(sum(result$padded_codes[padded]), "CNAE code")
    cli::cli_alert_info(
      "Padded {codes} with a leading zero in {.file {result$source_file[padded]}}."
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
  unchecked <- character()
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
    resolved <- normalizePath(paths, winslash = "/", mustWork = TRUE)
    escaped <- tryCatch(
      cnpj_escape_paths(con, resolved, shown = paths),
      empresasbr_unreadable_path = function(err) NULL
    )
    if (is.null(escaped)) {
      unchecked <- c(unchecked, table)
      next
    }
    sources <- paste(DBI::dbQuoteString(con, escaped), collapse = ", ")
    key_list <- paste(DBI::dbQuoteIdentifier(con, keys), collapse = ", ")
    duplicated <- DBI::dbGetQuery(
      con,
      paste0(
        "SELECT count(*) AS n FROM (SELECT 1 FROM read_parquet([",
        sources,
        "], hive_partitioning = false) GROUP BY ",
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
  if (length(unchecked) > 0L) {
    full_path <- normalizePath(parquet_dir, winslash = "/", mustWork = TRUE)
    cli::cli_warn(c(
      "The build finished, but duplicated keys were not checked in {.val {unchecked}}.",
      i = "DuckDB cannot read the files in {.path {parquet_dir}}.",
      i = if (!grepl("[*?[]", parquet_dir)) {
        "The full path is {.path {full_path}}."
      },
      i = "DuckDB uses {.code *}, {.code ?} and {.code [} as wildcards, and here it cannot read them as part of a name.",
      i = "Rename or move the folder, then run {.fn cnpj_build} again to check the keys."
    ))
  }
  return(invisible(result))
}

cnpj_count <- function(n, noun) {
  return(paste(
    format(n, big.mark = ",", scientific = FALSE),
    if (n == 1) noun else paste0(noun, "s")
  ))
}
