#' See what the cache holds
#'
#' Lists the months and ECF snapshots stored on disk, with the size of their ZIP
#' and Parquet files. [cnpj_cache_clear()] deletes them.
#'
#' The sizes count only the files that [cnpj_cache_clear()] can delete, so they
#' leave out your own files. A symbolic link to a file counts as zero bytes.
#'
#' @inheritParams cnpj_build
#'
#' @return A data frame of class `cnpj_cache` with one row per month and per ECF
#'   snapshot. Months come first, and each group is in date order. The columns
#'   are `source` (`"cnpj"` for months, `"ecf"` for snapshots), `month`,
#'   `zip_bytes`, `parquet_bytes` and `path`. The data frame has no rows if the
#'   directory is empty or does not exist.
#' @export
#' @examples
#' # A directory with a small file in the place of a downloaded ZIP.
#' dir <- tempfile("cache")
#' dir.create(file.path(dir, "2026-11"), recursive = TRUE)
#' writeLines("example", file.path(dir, "2026-11", "Cnaes.zip"))
#'
#' cnpj_cache(dir)
#'
#' unlink(dir, recursive = TRUE)
cnpj_cache <- function(dir = NULL) {
  dir <- path.expand(cnpj_check_dir(dir))
  cache <- cnpj_cached_periods(dir, names(empresasbr_source$sources))
  files <- cnpj_cached_files(cache)
  cache$zip_bytes <- vapply(files, \(x) cnpj_cached_size(x$zip), numeric(1))
  cache$parquet_bytes <- vapply(
    files,
    \(x) cnpj_cached_size(x$parquet),
    numeric(1)
  )
  cache <- cache[c("source", "month", "zip_bytes", "parquet_bytes", "path")]
  return(structure(cache, class = c("cnpj_cache", "data.frame"), dir = dir))
}

#' @export
print.cnpj_cache <- function(x, ...) {
  # Selecting columns drops the attribute.
  dir <- attr(x, "dir")
  if (!is.null(dir)) {
    cli::cat_line("Cache directory: ", dir)
  }
  if (nrow(x) == 0L) {
    cli::cat_line("No months or snapshots.")
    return(invisible(x))
  }
  shown <- x
  class(shown) <- "data.frame"
  shown$path <- NULL
  for (column in intersect(c("zip_bytes", "parquet_bytes"), names(shown))) {
    shown[[column]] <- vapply(
      shown[[column]],
      cnpj_format_bytes,
      character(1)
    )
  }
  names(shown) <- sub("_bytes$", "", names(shown))
  print(shown, row.names = FALSE)
  return(invisible(x))
}

#' Delete months from the cache
#'
#' Deletes the files that [cnpj_download()] and [cnpj_build()] stored for one
#' month or ECF snapshot, or for all of them. The package never deletes a month
#' by itself. [cnpj_cache()] shows what is on disk.
#'
#' With `what = "zip"`, the function deletes only the ZIP files. Queries still
#' work, because they read the Parquet files. To build the month again, download
#' the ZIP files first. The source keeps only the current ECF files, so you
#' cannot download the ZIP files of an older snapshot again.
#'
#' @section What is deleted:
#' The function deletes only files with the names that the package gives them.
#' Your own files stay, and so do the folders that hold them. `dir` itself also
#' stays.
#'
#' A symbolic link to a file loses only the link. If the folder of a selected
#' month, or a folder of the package inside it, is a symbolic link, the function
#' stops and deletes nothing.
#'
#' Files named `parquet/.tmp/previous-*.parquet` also stay, and the function
#' says so. They are previous versions that a build could not put back in place,
#' and each one can be the only copy.
#'
#' @section Builds and downloads in progress:
#' If a build is using one of the selected months or snapshots, the function
#' stops and deletes nothing. It does not detect a download in progress, so wait
#' for downloads to finish.
#'
#' @param month A month in `YYYY-MM` format, or `"all"`. There is no default,
#'   and `"latest"` is not accepted.
#' @param what `"all"` deletes everything the package stored. `"zip"` deletes
#'   only the ZIP files.
#' @param source `"cnpj"` for months, `"ecf"` for ECF snapshots, or both. A month
#'   and a snapshot can have the same label. `NULL` selects only the month if
#'   `month` is a label, and both sources if `month` is `"all"`.
#' @inheritParams cnpj_build
#'
#' @return Invisibly, the number of bytes freed.
#' @export
#' @examples
#' # A directory with small files in the place of a downloaded month.
#' dir <- tempfile("cache")
#' dir.create(file.path(dir, "2026-11"), recursive = TRUE)
#' writeLines("example", file.path(dir, "2026-11", "Cnaes.zip"))
#' writeLines("example", file.path(dir, "2026-11", "files.csv"))
#'
#' # Delete the ZIP files, then the rest of the month.
#' cnpj_cache_clear("2026-11", what = "zip", dir = dir)
#' cnpj_cache_clear("2026-11", dir = dir)
#'
#' unlink(dir, recursive = TRUE)
cnpj_cache_clear <- function(
  month,
  what = c("all", "zip"),
  source = NULL,
  dir = NULL
) {
  if (missing(month)) {
    month <- NULL
  }
  if (missing(what)) {
    what <- "all"
  }
  cnpj_check_clear(month, what, source)
  # unlink() does not expand `~` when `expand = FALSE`.
  dir <- path.expand(cnpj_check_dir(dir))
  periods <- cnpj_select_periods(dir, month, source)
  if (nrow(periods) == 0L) {
    cnpj_report_cleared(periods, what, 0, dir)
    return(invisible(0))
  }
  cnpj_check_links(periods)

  parquet_dirs <- file.path(periods$path, "parquet")
  locks <- list()
  on.exit(cnpj_unlock_all(locks))
  for (parquet_dir in parquet_dirs[dir.exists(parquet_dirs)]) {
    lock <- filelock::lock(file.path(parquet_dir, ".lock"), timeout = 0)
    if (is.null(lock)) {
      cli::cli_abort(c(
        "Cannot clear {.path {parquet_dir}} because a build is using it.",
        i = "Nothing was deleted. Try again when the build finishes."
      ))
    }
    locks[[parquet_dir]] <- lock
  }

  files <- cnpj_cached_files(periods)
  if (what == "zip") {
    files <- lapply(files, `[`, "zip")
  }
  paths <- lapply(files, unlist, use.names = FALSE)
  freed <- sum(vapply(paths, cnpj_cached_size, numeric(1)))
  cnpj_delete_cached(unlist(paths))

  cleared <- lengths(paths) > 0L
  if (what == "all") {
    # Windows cannot delete a locked file.
    cnpj_unlock_all(locks)
    unlink(file.path(parquet_dirs, ".lock"), expand = FALSE)
    for (folders in cnpj_period_folders(periods)) {
      cnpj_delete_empty(folders)
    }
    cleared <- cleared | !dir.exists(periods$path)
  }

  cnpj_report_cleared(periods[cleared, , drop = FALSE], what, freed, dir)
  if (what == "all") {
    cnpj_report_previous(parquet_dirs)
  }
  return(invisible(freed))
}

# Selection ------------------------------------------------------------------

cnpj_check_clear <- function(month, what, source, call = parent.frame()) {
  is_string <- function(x) is.character(x) && length(x) == 1L && !is.na(x)
  if (
    !is_string(month) ||
      !(month == "all" || grepl(empresasbr_source$month_pattern, month))
  ) {
    cli::cli_abort(
      c(
        "{.arg month} must be a single month in {.val YYYY-MM} format or {.val all}.",
        i = "A label such as {.val 2026-11} clears one month, and {.val all} clears every month and ECF snapshot.",
        i = "Run {.fn cnpj_cache} to see what is on disk."
      ),
      call = call
    )
  }
  if (!is_string(what) || !what %in% c("all", "zip")) {
    cli::cli_abort(
      "{.arg what} must be {.val all} or {.val zip}.",
      call = call
    )
  }
  sources <- names(empresasbr_source$sources)
  valid <- is.character(source) &&
    length(source) > 0L &&
    all(source %in% sources)
  if (!is.null(source) && !valid) {
    cli::cli_abort(
      "{.arg source} must be {.code NULL} or contain only {.or {.val {sources}}}.",
      call = call
    )
  }
  return(invisible(month))
}

# The months and snapshots on disk, in the order of the source configuration
# and then by date.
cnpj_cached_periods <- function(dir, sources) {
  periods <- lapply(sources, function(source) {
    root <- cnpj_source_root(source, dir)
    months <- list.files(root, pattern = empresasbr_source$month_pattern)
    months <- months[dir.exists(file.path(root, months))]
    return(data.frame(
      source = rep(source, length(months)),
      month = months,
      path = file.path(rep(root, length(months)), months)
    ))
  })
  return(do.call(rbind, periods))
}

cnpj_select_periods <- function(dir, month, source, call = parent.frame()) {
  if (is.null(source)) {
    source <- if (month == "all") names(empresasbr_source$sources) else "cnpj"
  }
  periods <- cnpj_cached_periods(dir, unique(source))
  if (month == "all") {
    return(periods)
  }
  periods <- periods[periods$month == month, , drop = FALSE]
  if (
    nrow(periods) == 0L &&
      !"ecf" %in% source &&
      month %in% cnpj_cached_periods(dir, "ecf")$month
  ) {
    cli::cli_abort(
      c(
        "{.path {dir}} has no month {.val {month}}, only an ECF snapshot with this label.",
        i = "Use {.code source = \"ecf\"} to clear the snapshot."
      ),
      call = call
    )
  }
  return(periods)
}

# The folders that the package creates for each month or snapshot, from the
# innermost to the outermost. The root of the cache belongs to the user.
cnpj_period_folders <- function(periods) {
  return(Map(
    function(path, source) {
      entry <- cnpj_source_config(source)
      parquet_dir <- file.path(path, "parquet")
      return(c(
        file.path(parquet_dir, c(names(entry$file_patterns), ".tmp")),
        parquet_dir,
        path,
        if (!entry$monthly) dirname(path)
      ))
    },
    periods$path,
    periods$source
  ))
}

# Links ----------------------------------------------------------------------

# Sys.readlink() finds links with a missing target, but no links on Windows.
# There, the resolved path of a link differs from its place in the folder.
cnpj_is_link <- function(path) {
  target <- Sys.readlink(path)
  parent <- normalizePath(dirname(path), winslash = "/", mustWork = FALSE)
  place <- file.path(sub("/$", "", parent), basename(path))
  resolved <- normalizePath(path, winslash = "/", mustWork = FALSE)
  # The case of a name can differ from the one on disk.
  moved <- file.exists(path) & tolower(resolved) != tolower(place)
  return((!is.na(target) & nzchar(target)) | moved)
}

cnpj_check_links <- function(periods, call = parent.frame()) {
  folders <- unique(unlist(cnpj_period_folders(periods), use.names = FALSE))
  linked <- folders[cnpj_is_link(folders)]
  if (length(linked) > 0L) {
    cli::cli_abort(
      c(
        "Cannot clear the cache through {cli::qty(linked)}{?a symbolic link/symbolic links}: {.path {linked}}.",
        i = "Nothing was deleted. Delete the files in the linked {cli::qty(linked)}folder{?s} yourself, or select other months."
      ),
      call = call
    )
  }
  return(invisible(periods))
}

# Files ----------------------------------------------------------------------

# The files that the package wrote in each month or snapshot. The manifest is
# last, because it can name Parquet files that no pattern matches.
cnpj_cached_files <- function(periods) {
  return(Map(
    function(path, source) {
      patterns <- cnpj_source_config(source)$file_patterns
      parquet_dir <- file.path(path, "parquet")
      manifest <- file.path(parquet_dir, "manifest.csv")
      return(list(
        zip = cnpj_list_matches(path, patterns),
        listing = cnpj_keep_files(file.path(path, "files.csv")),
        parquet = cnpj_cached_parquet(parquet_dir, patterns),
        # What killed builds left. cnpj_build() deletes the same folders.
        builds = list.files(
          file.path(parquet_dir, ".tmp"),
          "^build-",
          full.names = TRUE
        ),
        manifest = cnpj_keep_files(c(paste0(manifest, ".partial"), manifest))
      ))
    },
    periods$path,
    periods$source
  ))
}

# Leaves out folders and missing files, and keeps links with a missing target.
cnpj_keep_files <- function(paths) {
  exists <- file.exists(paths) | cnpj_is_link(paths)
  return(paths[exists & !dir.exists(paths)])
}

cnpj_list_matches <- function(folder, patterns) {
  files <- list.files(folder)
  matches <- lapply(patterns, grepl, files)
  return(cnpj_keep_files(file.path(folder, files[Reduce(`|`, matches)])))
}

# cnpj_build() names each Parquet file after its ZIP, in lower case. The
# manifest adds the files of ZIPs that no longer match the patterns.
cnpj_cached_parquet <- function(parquet_dir, patterns) {
  # Without a readable manifest, the names are enough.
  recorded <- tryCatch(
    suppressWarnings(cnpj_read_manifest(parquet_dir))$parquet_file,
    error = function(err) character()
  )
  paths <- lapply(names(patterns), function(table) {
    files <- list.files(file.path(parquet_dir, table), "[.]parquet$")
    zips <- sub("[.]parquet$", ".zip", files)
    own <- grepl(tolower(patterns[[table]]), zips) |
      file.path(table, files) %in% recorded
    return(file.path(parquet_dir, table, files[own]))
  })
  return(cnpj_keep_files(unlist(paths)))
}

# The size of files and of the folders of killed builds. Links count as zero,
# because deleting them frees no space.
cnpj_cached_size <- function(paths) {
  paths <- paths[!cnpj_is_link(paths)]
  folders <- paths[dir.exists(paths)]
  size <- sum(cnpj_file_size(setdiff(paths, folders)))
  for (folder in folders) {
    inside <- list.files(
      folder,
      all.files = TRUE,
      full.names = TRUE,
      no.. = TRUE
    )
    size <- size + cnpj_cached_size(inside)
  }
  return(size)
}

# Deletion -------------------------------------------------------------------

cnpj_unlock_all <- function(locks) {
  for (lock in locks) {
    filelock::unlock(lock)
  }
  return(invisible(NULL))
}

# Deletes files and the folders of killed builds. unlink() removes the links
# inside these folders and does not follow them.
cnpj_delete_cached <- function(paths, call = parent.frame()) {
  unlink(paths, recursive = TRUE, expand = FALSE)
  kept <- paths[file.exists(paths) | cnpj_is_link(paths)]
  if (length(kept) > 0L) {
    cli::cli_abort(
      c(
        "Could not delete {length(kept)} of {length(paths)} file{?s}: {.path {kept}}.",
        i = "Close the connections that use {cli::qty(kept)}{?it/them}, check the permissions of the folder, and try again."
      ),
      call = call
    )
  }
  return(invisible(paths))
}

# Deletes the folders that are empty, in the order given.
cnpj_delete_empty <- function(folders) {
  for (folder in folders[dir.exists(folders)]) {
    if (length(list.files(folder, all.files = TRUE, no.. = TRUE)) == 0L) {
      unlink(folder, recursive = TRUE, expand = FALSE)
    }
  }
  return(invisible(folders))
}

# Messages -------------------------------------------------------------------

cnpj_report_cleared <- function(periods, what, freed, dir) {
  if (nrow(periods) == 0L) {
    cli::cli_alert_info("Nothing to delete in {.path {dir}}.")
    return(invisible(periods))
  }
  files <- if (what == "zip") "ZIP files" else "files"
  labels <- paste(
    vapply(periods$source, cnpj_period, character(1)),
    periods$month
  )
  cli::cli_alert_success(
    "Deleted the {files} of {labels} from {.path {dir}} ({cnpj_format_bytes(freed)})."
  )
  return(invisible(periods))
}

cnpj_report_previous <- function(parquet_dirs) {
  previous <- list.files(
    file.path(parquet_dirs, ".tmp"),
    "^previous-.*[.]parquet$",
    full.names = TRUE
  )
  if (length(previous) > 0L) {
    cli::cli_alert_info(
      "Kept {.path {previous}}. A build could not put {cli::qty(previous)}{?this previous version/these previous versions} back in place, and {?it/each one} can be the only copy."
    )
  }
  return(invisible(previous))
}
