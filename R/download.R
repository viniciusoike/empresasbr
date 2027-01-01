#' List available months
#'
#' Lists the monthly releases of the open CNPJ data published by the Receita
#' Federal. The ECF files are not monthly, so they do not appear here.
#'
#' @return A character vector of months in `YYYY-MM` format, oldest first.
#' @export
#' @examplesIf interactive()
#' cnpj_months()
cnpj_months <- function() {
  return(cnpj_list_months())
}

cnpj_list_months <- function(max_tries = 10L, call = parent.frame()) {
  listing <- cnpj_source_listing(max_tries = max_tries)
  months <- listing$name[
    listing$directory & grepl(empresasbr_source$month_pattern, listing$name)
  ]
  if (length(months) == 0L) {
    cli::cli_abort(
      "The CNPJ source listing contains no monthly folders.",
      call = call
    )
  }
  return(sort(months))
}

#' List the files of a month
#'
#' Lists the ZIP files published for one month, with their sizes in the
#' source listing. The ECF files are not monthly, so they do not appear here.
#'
#' @param month A month in `YYYY-MM` format, or `"latest"` for the most recent
#'   release.
#'
#' @return A data frame with one row per file and the columns `month`,
#'   `table`, `file`, `size` (bytes) and `url`. `table` is `NA` for files
#'   that belong to none of the package's tables.
#' @export
#' @examplesIf interactive()
#' cnpj_files()
cnpj_files <- function(month = "latest") {
  files <- cnpj_list_files(month)
  files$modified <- NULL
  return(files)
}

# The rows of cnpj_files(), with an extra `modified` column.
cnpj_list_files <- function(month, max_tries = 10L, call = parent.frame()) {
  month <- cnpj_resolve_month(month, max_tries, call = call)
  listing <- tryCatch(
    cnpj_source_listing(paste0(month, "/"), max_tries = max_tries),
    empresasbr_source_not_found = function(err) {
      cli::cli_abort(
        c(
          "Month {.val {month}} is not available.",
          i = "See {.fn cnpj_months} for the available months."
        ),
        call = call
      )
    }
  )
  return(cnpj_listed_files(listing, "cnpj", month))
}

# The table of each source file, or NA for files that belong to no table.
cnpj_file_table <- function(files, source) {
  patterns <- cnpj_source_config(source)$file_patterns
  table <- rep(NA_character_, length(files))
  for (name in names(patterns)) {
    table[grepl(patterns[[name]], files)] <- name
  }
  return(table)
}

cnpj_listed_files <- function(listing, source, month) {
  listing <- listing[!listing$directory, , drop = FALSE]
  entry <- cnpj_source_config(source)
  return(data.frame(
    month = rep(month, nrow(listing)),
    table = cnpj_file_table(listing$name, source),
    file = listing$name,
    size = listing$size,
    url = cnpj_source_url(source, if (entry$monthly) month, listing$name),
    modified = listing$modified
  ))
}

# Lists the current files of a source that is not monthly, with the snapshot
# in `month` and an extra `modified` column.
cnpj_snapshot_files <- function(
  source,
  month,
  max_tries = 10L,
  call = parent.frame()
) {
  cnpj_check_month(month, call = call)
  listing <- cnpj_source_listing(source = source, max_tries = max_tries)
  listing <- listing[!listing$directory, , drop = FALSE]
  pattern <- cnpj_source_config(source)$snapshot_pattern
  modified <- listing$modified[grepl(pattern, listing$name)]
  if (length(modified) == 0L || anyNA(modified)) {
    cli::cli_abort(
      "The {toupper(source)} listing has no dated files; the source layout may have changed.",
      call = call
    )
  }
  snapshot <- substr(max(modified), 1, 7)
  if (!month %in% c("latest", snapshot)) {
    cli::cli_abort(
      c(
        "Snapshot {.val {month}} is not available. The current one is {.val {snapshot}}.",
        i = "The source has only the current files. Use {.code month = \"latest\"} or {.code month = \"{snapshot}\"}."
      ),
      call = call
    )
  }
  return(cnpj_listed_files(listing, source, snapshot))
}

# Deletes the local files whose modified time in the source changed, so that a
# download never resumes one version on top of another.
cnpj_delete_replaced <- function(files, month_dir, call = parent.frame()) {
  known <- data.frame(file = character(), modified = character())
  path <- file.path(month_dir, "files.csv")
  if (file.exists(path)) {
    known <- utils::read.csv(path)
  }
  recorded <- known$modified
  if (is.null(recorded)) {
    recorded <- rep(NA_character_, nrow(known))
  }
  recorded <- recorded[match(files$file, known$file)]
  # A local file without a recorded time may also be another version.
  unchanged <- (files$modified == recorded) %in% TRUE
  local <- file.exists(file.path(month_dir, files$file))
  replaced <- files$file[local & !unchanged]
  cnpj_delete_files(
    file.path(month_dir, replaced),
    "replaced in the source",
    call = call
  )
  return(invisible(replaced))
}

cnpj_delete_files <- function(path, reason, call = parent.frame()) {
  if (length(path) == 0L) {
    return(invisible(path))
  }
  cli::cli_alert_info(
    "{.file {basename(path)}}: {reason}; deleting the local {cli::qty(path)}cop{?y/ies}."
  )
  # unlink() does not expand `~` when `expand = FALSE`.
  unlink(path.expand(path), expand = FALSE)
  kept <- path[file.exists(path)]
  if (length(kept) > 0L) {
    cli::cli_abort(
      c(
        "Could not delete {.file {basename(kept)}} in {.path {dirname(kept[[1]])}}.",
        i = "Delete {cli::qty(kept)}{?it/them} and run {.fn cnpj_download} again."
      ),
      call = call
    )
  }
  return(invisible(path))
}

#' Download a month of CNPJ data
#'
#' Downloads the ZIP files of one month in parallel. Files already complete
#' are skipped, and partial files resume where they stopped, so running the
#' function again continues an interrupted download.
#'
#' @section Complete files:
#' The function checks the selected files before it downloads and after each
#' attempt. A file is complete when it has the size given by the source listing
#' and its beginning and end belong to the same ZIP. This check reads only a
#' few bytes. [cnpj_build()] tests the whole file.
#'
#' The function deletes the following files, says so, and downloads them from
#' the start.
#'
#' * Files of any size that are not ZIP files, such as a maintenance page of
#'   the server.
#' * Files of the listed size that are damaged ZIP files.
#' * Files that the source has replaced. For a complete monthly file whose
#'   modified time differs from the listing, the function compares its last
#'   bytes with the source. If they are equal, it keeps the file and sets the
#'   time of the source. If the source does not answer, it keeps the file and
#'   gives a warning. For the ECF files, a new modified time in the listing is
#'   enough.
#'
#' A ZIP file larger than the listed size stops the download with an error.
#'
#' @section Disk space:
#' The nine registry tables of a month take about 7.5 GB of ZIP files and 5.5 GB
#' of Parquet files, and disk use peaks at about 17 GB during the build.
#' `simples` adds about 0.3 GB of ZIP and 0.2 GB of Parquet files.
#'
#' The package keeps every month until you delete it. [cnpj_cache()] shows the
#' months on disk and their sizes, and [cnpj_cache_clear()] deletes them.
#'
#' @section ECF snapshots:
#' `regime_tributario` and `imunes_isentas` come from the ECF files, which are
#' not monthly. The source replaces them under the same names and keeps only
#' the current ones. The package stores them as a snapshot in
#' `<dir>/ecf/<YYYY-MM>/`, and both tables share the same snapshot. The label
#' is the month (UTC) in which the source last changed one of its
#' `entidades-*.zip` files. The folder has the same layout as a month folder:
#' the ZIP files, `files.csv` with the source listing, and the `parquet`
#' directory written by [cnpj_build()]. For these files, `files.csv` also
#' records the last-modified time.
#'
#' `imunes_isentas` has one row per return of an immune or exempt entity for
#' one period. `regime_tributario` covers the other tax regimes, with one row
#' per company, year, SCP and regime in each source file.
#'
#' When the source has replaced a file since the last download, the function
#' deletes the local ZIP and downloads the new one from the start.
#'
#' @param month A month in `YYYY-MM` format, or `"latest"` for the most recent
#'   release. For `regime_tributario` and `imunes_isentas`, `month` is a
#'   snapshot, and only the current one can be downloaded. Use `"latest"` to
#'   select them together with monthly tables.
#' @param tables One or more tables to download: `empresas`,
#'   `estabelecimentos`, `socios`, `cnaes`, `motivos`, `municipios`,
#'   `naturezas`, `paises`, `qualificacoes`, `simples`, `regime_tributario` or
#'   `imunes_isentas`. There is no default, because a full month takes several
#'   gigabytes.
#' @param dir Root directory for downloads. Files are stored in a
#'   subdirectory named after the month, or in `ecf/<YYYY-MM>` for an ECF
#'   snapshot. `NULL` uses the
#'   `empresasbr.cache_dir` option or, when the option is unset, the user
#'   cache directory given by [tools::R_user_dir()]. [cnpj_cache()] shows what
#'   this directory holds.
#' @param max_tries Maximum number of attempts. The limit applies to each
#'   request for the source listing and to the downloads. Waits between
#'   attempts start at 2 seconds and grow up to 1 minute for the listing and 5
#'   minutes for the downloads.
#'
#' @return Invisibly, a data frame with one row per file of the selected
#'   tables. It has the columns of [cnpj_files()] and an extra `path` column.
#'   For ECF files, `month` holds the snapshot.
#' @export
#' @examplesIf interactive()
#' cnpj_download(tables = "cnaes")
cnpj_download <- function(
  month = "latest",
  tables = NULL,
  dir = NULL,
  max_tries = 10L
) {
  cnpj_require_tables(tables)
  tables <- cnpj_check_tables(tables)
  dir <- cnpj_check_dir(dir)
  cnpj_check_not_example(dir)
  if (
    !is.numeric(max_tries) ||
      length(max_tries) != 1L ||
      is.na(max_tries) ||
      max_tries < 1
  ) {
    cli::cli_abort("{.arg max_tries} must be a positive number.")
  }

  sources <- cnpj_table_sources(tables, month)
  if (length(sources) > 1L) {
    files <- lapply(sources, function(tables) {
      return(cnpj_download(month, tables, dir, max_tries))
    })
    return(invisible(do.call(rbind, unname(files))))
  }
  source <- names(sources)
  monthly <- cnpj_source_config(source)$monthly

  files <- if (monthly) {
    cnpj_list_files(month, max_tries)
  } else {
    cnpj_snapshot_files(source, month, max_tries)
  }
  month <- files$month[[1L]]
  month_dir <- file.path(cnpj_source_root(source, dir), month)
  dir.create(month_dir, recursive = TRUE, showWarnings = FALSE)
  if (!monthly) {
    cnpj_delete_replaced(files, month_dir)
  }
  # cnpj_build() checks the downloads against this listing without a network
  # call.
  utils::write.csv(
    files[, c("table", "file", "size", if (!monthly) "modified")],
    file.path(month_dir, "files.csv"),
    row.names = FALSE
  )
  files <- files[files$table %in% tables, , drop = FALSE]
  missing <- setdiff(tables, files$table)
  if (length(missing) > 0L) {
    cli::cli_abort(
      "The {month} listing has no files for {.val {missing}}; the source layout may have changed."
    )
  }
  if (!all(is.finite(files$size) & files$size > 0)) {
    cli::cli_abort("The {month} listing has files without a valid size.")
  }

  files$path <- file.path(month_dir, files$file)
  rownames(files) <- NULL
  cnpj_fetch(files, max_tries = max_tries, source_time = monthly)
  files$modified <- NULL
  return(invisible(files))
}

cnpj_cache_dir <- function() {
  dir <- getOption("empresasbr.cache_dir")
  if (is.null(dir)) {
    return(tools::R_user_dir("empresasbr", which = "cache"))
  }
  if (!is.character(dir) || length(dir) != 1L || is.na(dir) || !nzchar(dir)) {
    cli::cli_abort(
      "The {.code empresasbr.cache_dir} option must be a single directory path."
    )
  }
  return(dir)
}

cnpj_require_tables <- function(tables, call = parent.frame()) {
  if (is.null(tables)) {
    cli::cli_abort(
      c(
        "{.arg tables} is required.",
        i = "Choose one or more of {.or {.val {cnpj_check_tables(NULL)}}}."
      ),
      call = call
    )
  }
  return(invisible(tables))
}

cnpj_check_tables <- function(tables, call = parent.frame()) {
  all_tables <- unlist(lapply(
    unname(empresasbr_source$sources),
    function(entry) names(entry$file_patterns)
  ))
  if (is.null(tables)) {
    return(all_tables)
  }
  if (
    !is.character(tables) ||
      length(tables) == 0L ||
      !all(tables %in% all_tables)
  ) {
    cli::cli_abort(
      c(
        "{.arg tables} must contain CNPJ table names.",
        i = "Valid tables: {.val {all_tables}}."
      ),
      call = call
    )
  }
  return(unique(tables))
}

cnpj_check_dir <- function(dir, call = parent.frame()) {
  if (is.null(dir)) {
    return(cnpj_cache_dir())
  }
  if (!is.character(dir) || length(dir) != 1L || is.na(dir) || !nzchar(dir)) {
    cli::cli_abort("{.arg dir} must be a single directory path.", call = call)
  }
  return(dir)
}

cnpj_check_month <- function(month, arg = "month", call = parent.frame()) {
  if (
    !is.character(month) ||
      length(month) != 1L ||
      is.na(month) ||
      !(month == "latest" || grepl(empresasbr_source$month_pattern, month))
  ) {
    cli::cli_abort(
      "{.arg {arg}} must be {.val latest} or a single month in {.val YYYY-MM} format.",
      call = call
    )
  }
  return(invisible(month))
}

cnpj_resolve_month <- function(
  month,
  max_tries = 10L,
  call = parent.frame()
) {
  cnpj_check_month(month, call = call)
  if (month == "latest") {
    months <- cnpj_list_months(max_tries, call = call)
    return(months[[length(months)]])
  }
  return(month)
}

# With `source_time = FALSE`, the local files keep the time of the download
# instead of the modified time given by the source. cnpj_build() needs that
# time to find the Parquet files that are older than their ZIP.
cnpj_fetch <- function(
  files,
  max_tries = 10L,
  backoff = \(n) min(2^n, 300),
  source_time = TRUE
) {
  dir <- dirname(files$path[[1L]])
  done <- cnpj_check_files(files, source_time)
  if (all(done)) {
    cli::cli_alert_success(
      "{nrow(files)} file{?s} already complete in {.path {dir}}."
    )
    return(invisible(files$path))
  }
  if (any(done)) {
    cli::cli_alert_info("Skipping {sum(done)} complete file{?s}.")
  }
  n_todo <- sum(!done)
  remaining <- sum(files$size[!done] - cnpj_file_size(files$path[!done]))
  cli::cli_alert_info(
    "Downloading {n_todo} file{?s} ({cnpj_format_bytes(remaining)}) to {.path {dir}}."
  )

  result <- NULL
  for (attempt in seq_len(max_tries)) {
    todo <- which(!done)
    offsets <- cnpj_file_size(files$path[todo])
    result <- curl::multi_download(
      files$url[todo],
      files$path[todo],
      resume = TRUE,
      progress = interactive(),
      connecttimeout = 30,
      low_speed_time = 120,
      low_speed_limit = 1024,
      # Fail on HTTP errors instead of writing error pages into the ZIPs.
      failonerror = TRUE,
      filetime = source_time,
      userpwd = paste0(empresasbr_source$share_token, ":"),
      useragent = empresasbr_source$user_agent
    )
    done[todo] <- cnpj_check_files(files[todo, , drop = FALSE], source_time)
    if (all(done)) {
      break
    }
    if (attempt < max_tries) {
      cli::cli_alert_warning(
        "{sum(!done)} file{?s} incomplete; retrying (attempt {attempt + 1} of {max_tries})."
      )
      Sys.sleep(backoff(attempt))
    }
  }

  if (!all(done)) {
    failed <- files$file[!done]
    unsuccessful <- !result$success %in% TRUE
    errors <- unique(stats::na.omit(result$error[unsuccessful]))
    # HTTP status 200 means that the server sent the whole file, or another
    # page, instead of the rest of the file. curl then leaves the file as it
    # was.
    refused <- offsets > 0 & unsuccessful & result$status_code %in% 200L
    not_resumed <- files$file[todo][refused]
    cli::cli_abort(c(
      "Could not download {length(failed)} file{?s} after {max_tries} attempt{?s}: {.file {failed}}.",
      x = if (length(errors) > 0L) "Last error: {errors[[1]]}",
      i = if (length(not_resumed) > 0L) {
        "The server did not resume {.file {not_resumed}}. If this happens again, delete {?it/them} from {.path {dir}} and run {.fn cnpj_download} to start from the beginning."
      },
      i = if (length(setdiff(failed, not_resumed)) > 0L) {
        "Partial files are kept; run {.fn cnpj_download} again to resume."
      }
    ))
  }
  cli::cli_alert_success("Downloaded {n_todo} file{?s} to {.path {dir}}.")
  return(invisible(files$path))
}

# Tells which files are complete, and deletes the ones that are not the listed
# ZIP. With `source_time = TRUE`, a complete file should have the modified time
# of the source.
cnpj_check_files <- function(files, source_time, call = parent.frame()) {
  not_zip <- vapply(files$path, cnpj_not_zip, logical(1))
  cnpj_delete_files(files$path[not_zip], "not a ZIP file", call = call)
  cnpj_check_sizes(files, call = call)

  complete <- which(cnpj_file_size(files$path) == files$size)
  damaged <- vapply(files$path[complete], cnpj_zip_damaged, logical(1))
  cnpj_delete_files(files$path[complete[damaged]], "damaged ZIP", call = call)
  if (source_time) {
    cnpj_check_versions(files[complete[!damaged], , drop = FALSE], call = call)
  }
  return(cnpj_file_size(files$path) == files$size)
}

# A complete file with another modified time may be a copy or an older version
# of the same size, so its last bytes are compared with the source.
cnpj_check_versions <- function(files, call = parent.frame()) {
  modified <- as.POSIXct(
    files$modified,
    format = "%Y-%m-%dT%H:%M:%SZ",
    tz = "UTC"
  )
  delay <- abs(as.numeric(file.mtime(files$path)) - as.numeric(modified))
  suspect <- which(delay > 2)
  same <- vapply(
    suspect,
    function(i) {
      return(cnpj_matches_source(
        files$path[[i]],
        files$url[[i]],
        files$size[[i]]
      ))
    },
    logical(1)
  )
  # The next call then needs no request for these files.
  confirmed <- suspect[same %in% TRUE]
  Sys.setFileTime(files$path[confirmed], modified[confirmed])
  unknown <- files$file[suspect[is.na(same)]]
  if (length(unknown) > 0L) {
    cli::cli_warn(
      "Could not check whether {.file {unknown}} {?is/are} the current version; keeping the local {cli::qty(unknown)}cop{?y/ies}.",
      call = call
    )
  }
  cnpj_delete_files(
    files$path[suspect[same %in% FALSE]],
    "replaced in the source",
    call = call
  )
  return(invisible(files))
}

cnpj_check_sizes <- function(files, call = parent.frame()) {
  oversized <- cnpj_file_size(files$path) > files$size
  if (any(oversized)) {
    cli::cli_abort(
      c(
        "{sum(oversized)} file{?s} exceed{?s/} the size in the source listing: {.file {files$file[oversized]}}.",
        i = "The source may have replaced them. Delete the oversized files and download again."
      ),
      call = call
    )
  }
  return(invisible(files))
}

cnpj_file_size <- function(path) {
  size <- file.size(path)
  size[is.na(size)] <- 0
  return(unname(size))
}

cnpj_format_bytes <- function(bytes) {
  return(format(
    structure(bytes, class = "object_size"),
    units = "auto",
    standard = "SI"
  ))
}
