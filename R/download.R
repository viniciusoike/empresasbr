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
  listing <- cnpj_source_listing()
  months <- listing$name[
    listing$directory & grepl(empresasbr_source$month_pattern, listing$name)
  ]
  if (length(months) == 0L) {
    cli::cli_abort("The CNPJ source listing contains no monthly folders.")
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
  month <- cnpj_resolve_month(month, call = environment())
  listing <- tryCatch(
    cnpj_source_listing(paste0(month, "/")),
    empresasbr_source_not_found = function(err) {
      cli::cli_abort(
        c(
          "Month {.val {month}} is not available.",
          i = "See {.fn cnpj_months} for the available months."
        ),
        call = call("cnpj_files")
      )
    }
  )
  return(cnpj_listed_files(listing, "cnpj", month))
}

cnpj_listed_files <- function(listing, source, month) {
  listing <- listing[!listing$directory, , drop = FALSE]
  table <- rep(NA_character_, nrow(listing))
  entry <- cnpj_source_config(source)
  patterns <- entry$file_patterns
  for (name in names(patterns)) {
    table[grepl(patterns[[name]], listing$name)] <- name
  }
  return(data.frame(
    month = rep(month, nrow(listing)),
    table = table,
    file = listing$name,
    size = listing$size,
    url = cnpj_source_url(source, if (entry$monthly) month, listing$name)
  ))
}

# Lists the current files of a source that is not monthly, with the snapshot
# in `month` and an extra `modified` column.
cnpj_snapshot_files <- function(source, month, call = parent.frame()) {
  cnpj_check_month(month, call = call)
  listing <- cnpj_source_listing(source = source)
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
  files <- cnpj_listed_files(listing, source, snapshot)
  files$modified <- listing$modified
  return(files)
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
  if (length(replaced) == 0L) {
    return(invisible(replaced))
  }
  cli::cli_alert_info(
    "The source replaced {.file {replaced}}; deleting the old version."
  )
  unlink(file.path(month_dir, replaced))
  kept <- replaced[file.exists(file.path(month_dir, replaced))]
  if (length(kept) > 0L) {
    cli::cli_abort(
      "Could not delete the old version of {.file {kept}} in {.path {month_dir}}.",
      call = call
    )
  }
  return(invisible(replaced))
}

#' Download a month of CNPJ data
#'
#' Downloads the ZIP files of one month in parallel. Files already complete
#' are skipped, and partial files resume where they stopped, so running the
#' function again continues an interrupted download. A file is complete when
#' its size matches the source listing.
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
#'   cache directory given by [tools::R_user_dir()].
#' @param max_tries Maximum download attempts per call. Waits between
#'   attempts grow from 2 seconds to 5 minutes.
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
    cnpj_files(month)
  } else {
    cnpj_snapshot_files(source, month)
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
  files$modified <- NULL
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
  if (!is.character(dir) || length(dir) != 1L || is.na(dir)) {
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

cnpj_resolve_month <- function(month, call = parent.frame()) {
  cnpj_check_month(month, call = call)
  if (month == "latest") {
    months <- cnpj_months()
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
  cnpj_check_sizes(files)
  done <- cnpj_file_size(files$path) == files$size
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
      useragent = "empresasbr (https://github.com/viniciusoike/empresasbr)"
    )
    cnpj_check_sizes(files[todo, , drop = FALSE])
    done[todo] <- cnpj_file_size(files$path[todo]) == files$size[todo]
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
    errors <- unique(stats::na.omit(result$error[!result$success %in% TRUE]))
    cli::cli_abort(c(
      "Could not download {length(failed)} file{?s} after {max_tries} attempt{?s}: {.file {failed}}.",
      x = if (length(errors) > 0L) "Last error: {errors[[1]]}",
      i = "Partial files are kept; run {.fn cnpj_download} again to resume."
    ))
  }
  cli::cli_alert_success("Downloaded {n_todo} file{?s} to {.path {dir}}.")
  return(invisible(files$path))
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
