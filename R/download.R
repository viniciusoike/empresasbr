#' List available months
#'
#' Lists the monthly releases of the open CNPJ data published by the Receita
#' Federal.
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
#' source listing.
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
  listing <- listing[!listing$directory, , drop = FALSE]
  table <- rep(NA_character_, nrow(listing))
  patterns <- cnpj_source_config()$file_patterns
  for (name in names(patterns)) {
    table[grepl(patterns[[name]], listing$name)] <- name
  }
  return(data.frame(
    month = rep(month, nrow(listing)),
    table = table,
    file = listing$name,
    size = listing$size,
    url = cnpj_source_url("cnpj", month, listing$name)
  ))
}

#' Download a month of CNPJ data
#'
#' Downloads the ZIP files of one month in parallel. Files already complete
#' are skipped, and partial files resume where they stopped, so running the
#' function again continues an interrupted download. A file is complete when
#' its size matches the source listing.
#'
#' @inheritParams cnpj_files
#' @param tables One or more tables to download: `empresas`,
#'   `estabelecimentos`, `socios`, `cnaes`, `motivos`, `municipios`,
#'   `naturezas`, `paises`, `qualificacoes` or `simples`. There is no
#'   default, because a full month takes several gigabytes.
#' @param dir Root directory for downloads. Files are stored in a
#'   subdirectory named after the month. `NULL` uses the
#'   `empresasbr.cache_dir` option or, when the option is unset, the user
#'   cache directory given by [tools::R_user_dir()].
#' @param max_tries Maximum download attempts per call. Waits between
#'   attempts grow from 2 seconds to 5 minutes.
#'
#' @return Invisibly, the data frame returned by [cnpj_files()] for the
#'   selected tables, with an extra `path` column.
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

  files <- cnpj_files(month)
  month <- files$month[[1L]]
  month_dir <- file.path(dir, month)
  dir.create(month_dir, recursive = TRUE, showWarnings = FALSE)
  # cnpj_build() checks the downloads against this listing without a network
  # call.
  utils::write.csv(
    files[, c("table", "file", "size")],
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
  cnpj_fetch(files, max_tries = max_tries)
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
        i = "Choose one or more of {.or {.val {names(cnpj_source_config()$file_patterns)}}}."
      ),
      call = call
    )
  }
  return(invisible(tables))
}

cnpj_check_tables <- function(tables, call = parent.frame()) {
  all_tables <- names(cnpj_source_config()$file_patterns)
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

cnpj_resolve_month <- function(month, call = parent.frame()) {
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
    months <- cnpj_months()
    return(months[[length(months)]])
  }
  return(month)
}

cnpj_fetch <- function(files, max_tries = 10L, backoff = \(n) min(2^n, 300)) {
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
