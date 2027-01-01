#' See what the cache holds
#'
#' Lists the months and ECF snapshots stored on disk, with the size of their ZIP
#' and Parquet files. [cnpj_cache_clear()] deletes them.
#'
#' The sizes count only the files that [cnpj_cache_clear()] can delete, so they
#' leave out your own files. Symbolic links and the files in linked folders count
#' as zero bytes. `parquet_bytes` includes the temporary files of killed builds.
#'
#' @inheritParams cnpj_build
#'
#' @return A data frame of class `cnpj_cache` with one row per month and per ECF
#'   snapshot. Months come first, and each group is in date order. The columns
#'   are `source` (`"cnpj"` for months, `"ecf"` for snapshots), `month`,
#'   `zip_bytes`, `parquet_bytes` and `path`. The data frame has no rows if the
#'   directory has no files of the package or does not exist.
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
  found <- lengths(lapply(files, unlist)) > 0L
  cache <- cache[found, , drop = FALSE]
  rownames(cache) <- NULL

  linked <- cnpj_linked_folders(cache)
  total_size <- function(paths) {
    for (folder in linked) {
      paths <- paths[!startsWith(paths, paste0(folder, "/"))]
    }
    return(sum(cnpj_cached_size(paths)))
  }
  cache$zip_bytes <- vapply(files[found], \(x) total_size(x$zip), numeric(1))
  cache$parquet_bytes <- vapply(
    files[found],
    \(x) total_size(c(x$parquet, x$leftover)),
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
#' With `what = "zip"`, the function deletes only the ZIP files that
#' [cnpj_build()] no longer needs. Queries still work, because they read the
#' Parquet files. A table keeps all its ZIP files, and a message says so, in the
#' following cases.
#'
#' * One of its ZIP files is not converted yet, or was replaced after the build.
#' * One of its Parquet files is missing or damaged.
#' * Its build stopped before the last file.
#'
#' To find these cases, the function reads the Parquet files, which can take a
#' while for a full month.
#'
#' To build the month again, download the ZIP files first. The source keeps only
#' the current ECF files, so you cannot download the ZIP files of an older
#' snapshot again.
#'
#' @section What is deleted:
#' The function deletes only files with the names that the package gives them.
#' Your own files stay, and so do the folders that hold them. A message names the
#' months that keep other files. `dir` itself also stays.
#'
#' The Parquet files of a month go first, then its ZIP files, and its `files.csv`
#' and `manifest.csv` go last. If a file cannot be deleted, the function stops and
#' says what it already deleted. Call it again to delete the rest.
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
#'   only the ZIP files that [cnpj_build()] no longer needs.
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
#' # This keeps the ZIP file, because it is not converted to Parquet yet.
#' cnpj_cache_clear("2026-11", what = "zip", dir = dir)
#'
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
  cnpj_check_not_example(dir)
  if (is.null(source)) {
    source <- if (month == "all") names(empresasbr_source$sources) else "cnpj"
  }
  selected <- cnpj_select_periods(dir, month, unique(source))
  cnpj_check_links(selected)

  # Each step finishes before the next one, so a month keeps the files that
  # describe it until the others are gone.
  steps <- list("zip")
  if (what == "all") {
    steps <- list(
      c("parquet", "leftover"),
      "zip",
      c("listing", "manifest")
    )
  }
  parts <- c(unlist(steps), if (what == "all") "lock")
  files <- cnpj_clearable_files(selected, what)
  found <- vapply(files, \(x) length(unlist(x[parts])) > 0L, logical(1))
  # Locking creates a file, so it is only for the folders with files to delete.
  periods <- selected[found, , drop = FALSE]
  locks <- list()
  on.exit(cnpj_unlock_all(locks))
  for (path in periods$path[dir.exists(file.path(periods$path, "parquet"))]) {
    parquet_dir <- file.path(path, "parquet")
    lock <- cnpj_lock(parquet_dir)
    if (is.null(lock)) {
      cli::cli_abort(c(
        "Cannot clear {.path {parquet_dir}} because a build is using it.",
        i = "Nothing was deleted. Try again when the build finishes."
      ))
    }
    locks[[path]] <- lock
  }

  # A build may have finished before the lock.
  files <- cnpj_clearable_files(periods, what)
  all_paths <- as.character(unlist(lapply(files, `[`, unlist(steps))))
  freed <- sum(cnpj_cached_size(all_paths))
  for (path in periods$path) {
    for (step in steps) {
      cnpj_delete_cached(unlist(files[[path]][step]), all_paths, dir)
    }
    if (what == "all") {
      # Windows cannot delete a locked file.
      cnpj_unlock_all(locks[names(locks) == path])
      unlink(file.path(path, "parquet", ".lock"), expand = FALSE)
      cnpj_delete_empty(cnpj_period_folders(periods)[[path]])
    }
  }

  cnpj_report_cleared(periods, what, freed, dir, month, source)
  if (what == "zip") {
    cnpj_report_unbuilt(selected, dir)
  } else {
    cnpj_report_kept(periods, selected)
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
      root = rep(root, length(months)),
      path = file.path(rep(root, length(months)), months)
    ))
  })
  return(do.call(rbind, periods))
}

cnpj_select_periods <- function(dir, month, source, call = parent.frame()) {
  periods <- cnpj_cached_periods(dir, source)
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
# innermost to the outermost. The root of the cache belongs to the user. The
# paths start like the ones of the files, which dirname() would change on
# Windows.
cnpj_period_folders <- function(periods) {
  return(Map(
    function(path, source, root) {
      entry <- cnpj_source_config(source)
      parquet_dir <- file.path(path, "parquet")
      return(c(
        file.path(parquet_dir, c(names(entry$file_patterns), ".tmp")),
        parquet_dir,
        path,
        if (!entry$monthly) root
      ))
    },
    periods$path,
    periods$source,
    periods$root
  ))
}

# Links ----------------------------------------------------------------------

# Sys.readlink() finds links with a missing target, but no links on Windows.
# There, the resolved path of a link differs from its place in the folder.
# normalizePath() resolves links on Windows since R 4.0.0.
cnpj_is_link <- function(path) {
  target <- Sys.readlink(path)
  parent <- normalizePath(dirname(path), winslash = "/", mustWork = FALSE)
  place <- file.path(sub("/$", "", parent), basename(path))
  resolved <- normalizePath(path, winslash = "/", mustWork = FALSE)
  # The case of a name can differ from the one on disk.
  moved <- file.exists(path) & tolower(resolved) != tolower(place)
  return((!is.na(target) & nzchar(target)) | moved)
}

cnpj_linked_folders <- function(periods) {
  folders <- unique(unlist(cnpj_period_folders(periods), use.names = FALSE))
  return(folders[cnpj_is_link(as.character(folders))])
}

cnpj_check_links <- function(periods, call = parent.frame()) {
  linked <- cnpj_linked_folders(periods)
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

# The files that the package wrote in each month or snapshot, named by its path.
cnpj_cached_files <- function(periods) {
  return(Map(
    function(path, source) {
      patterns <- cnpj_source_config(source)$file_patterns
      parquet_dir <- file.path(path, "parquet")
      manifest_path <- file.path(parquet_dir, "manifest.csv")
      manifest <- cnpj_cached_manifest(parquet_dir)
      # The folders of killed builds, which cnpj_build() also deletes.
      builds <- list.files(
        file.path(parquet_dir, ".tmp"),
        "^build-",
        full.names = TRUE
      )
      return(list(
        zip = cnpj_list_matches(path, patterns),
        parquet = cnpj_cached_parquet(parquet_dir, patterns, manifest),
        leftover = c(
          builds,
          cnpj_keep_files(paste0(manifest_path, ".partial"))
        ),
        listing = cnpj_keep_files(file.path(path, "files.csv")),
        manifest = cnpj_keep_files(manifest_path),
        lock = cnpj_keep_files(file.path(parquet_dir, ".lock"))
      ))
    },
    periods$path,
    periods$source
  ))
}

# The files that cnpj_cache_clear() can delete.
cnpj_clearable_files <- function(periods, what) {
  files <- cnpj_cached_files(periods)
  if (what == "zip") {
    for (i in seq_along(files)) {
      files[[i]]$zip <- cnpj_built_zips(
        files[[i]]$zip,
        periods$path[[i]],
        periods$source[[i]]
      )
    }
  }
  return(files)
}

# A table keeps all its ZIPs if queries cannot read it or if one of them is not
# built, because cnpj_build() needs all of them to convert that one.
cnpj_built_zips <- function(zips, month_dir, source) {
  manifest <- cnpj_cached_manifest(file.path(month_dir, "parquet"))
  file <- basename(zips)
  table <- cnpj_file_table(file, source)
  files <- data.frame(
    table = table,
    file = file,
    size = cnpj_file_size(zips),
    parquet_file = cnpj_parquet_file(table, file)
  )
  built <- cnpj_is_built(files, manifest, month_dir, source)
  # Older manifests lack `table_complete`, so their tables count as complete.
  stopped <- manifest$table[manifest$table_complete %in% FALSE]
  return(zips[!table %in% c(table[!built], stopped)])
}

# An unreadable manifest counts as empty, so that no ZIP counts as built.
cnpj_cached_manifest <- function(parquet_dir) {
  return(tryCatch(
    suppressWarnings(cnpj_read_manifest(parquet_dir)),
    error = function(err) as.data.frame(lapply(cnpj_manifest_columns, vector))
  ))
}

# Links count as they are, so a link with a missing target exists.
cnpj_on_disk <- function(paths) {
  return(file.exists(paths) | cnpj_is_link(paths))
}

cnpj_keep_files <- function(paths) {
  return(paths[cnpj_on_disk(paths) & !dir.exists(paths)])
}

cnpj_list_matches <- function(folder, patterns) {
  files <- list.files(folder)
  matches <- lapply(patterns, grepl, files)
  return(cnpj_keep_files(file.path(folder, files[Reduce(`|`, matches)])))
}

# cnpj_build() names each Parquet file after its ZIP, in lower case. The
# manifest adds the files of ZIPs that no longer match the patterns.
cnpj_cached_parquet <- function(parquet_dir, patterns, manifest) {
  paths <- lapply(names(patterns), function(table) {
    files <- list.files(file.path(parquet_dir, table), "[.]parquet$")
    zips <- sub("[.]parquet$", ".zip", files)
    own <- grepl(tolower(patterns[[table]]), zips) |
      file.path(table, files) %in% manifest$parquet_file
    return(file.path(parquet_dir, table, files[own]))
  })
  return(cnpj_keep_files(unlist(paths)))
}

# The size of each file or folder of a killed build. Links count as zero, because
# deleting them frees no space.
cnpj_cached_size <- function(paths) {
  size <- ifelse(cnpj_is_link(paths), 0, cnpj_file_size(paths))
  for (i in which(dir.exists(paths) & !cnpj_is_link(paths))) {
    inside <- list.files(
      paths[[i]],
      all.files = TRUE,
      full.names = TRUE,
      no.. = TRUE
    )
    size[[i]] <- sum(cnpj_cached_size(inside))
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
# inside these folders and does not follow them. `all_paths` holds every path of
# the call, so that the error can say which ones are gone.
cnpj_delete_cached <- function(paths, all_paths, dir, call = parent.frame()) {
  paths <- as.character(paths)
  unlink(paths, recursive = TRUE, expand = FALSE)
  kept <- paths[cnpj_on_disk(paths)]
  if (length(kept) > 0L) {
    kept <- cnpj_relative_path(kept, dir)
    gone <- cnpj_relative_path(all_paths[!cnpj_on_disk(all_paths)], dir)
    cli::cli_abort(
      c(
        "Could not delete {length(kept)} file{?s} in {.path {dir}}: {.file {kept}}.",
        i = if (length(gone) > 0L) {
          "Already deleted: {.file {gone}}."
        } else {
          "Nothing was deleted."
        },
        i = "An open query can hold a Parquet file. Close its connection with {.fn DBI::dbDisconnect}, or check the permissions of the folder, and try again."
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

cnpj_relative_path <- function(paths, dir) {
  return(substring(paths, nchar(dir) + 2L))
}

cnpj_period_labels <- function(sources, months) {
  return(paste(vapply(sources, cnpj_period, character(1)), months))
}

cnpj_report_cleared <- function(periods, what, freed, dir, month, source) {
  files <- if (what == "zip") "ZIP files" else "files"
  if (nrow(periods) == 0L) {
    labels <- if (month == "all") {
      paste("any", vapply(source, cnpj_period, character(1)))
    } else {
      cnpj_period_labels(source, month)
    }
    cli::cli_alert_info(
      "Nothing to delete for {.or {labels}} in {.path {dir}}. Run {.fn cnpj_cache} to see what is on disk."
    )
    return(invisible(periods))
  }
  labels <- cnpj_period_labels(periods$source, periods$month)
  cli::cli_alert_success(
    "Deleted the {files} of {labels} from {.path {dir}} ({cnpj_format_bytes(freed)})."
  )
  return(invisible(periods))
}

# After a clear, the ZIPs on disk are the ones that had to stay.
cnpj_report_unbuilt <- function(selected, dir) {
  kept <- unlist(lapply(cnpj_cached_files(selected), `[[`, "zip"))
  if (length(kept) > 0L) {
    kept <- cnpj_relative_path(kept, dir)
    cli::cli_alert_info(
      "Kept {length(kept)} ZIP file{?s} that {.fn cnpj_build} still needs: {.file {kept}}. Build {?its table/their tables} first, or use {.code what = \"all\"} to delete {?it/them}."
    )
  }
  return(invisible(kept))
}

# Reports the cleared folders that stay, and the previous versions in all the
# selected ones.
cnpj_report_kept <- function(cleared, selected) {
  left <- cleared$path[dir.exists(cleared$path)]
  if (length(left) > 0L) {
    cli::cli_alert_info("Other files stay in {.path {left}}.")
  }
  previous <- list.files(
    file.path(selected$path, "parquet", ".tmp"),
    "^previous-.*[.]parquet$",
    full.names = TRUE
  )
  if (length(previous) > 0L) {
    cli::cli_alert_info(
      "Kept {.path {previous}}. A build could not put {cli::qty(previous)}{?this previous version/these previous versions} back in place, and {?it/each one} can be the only copy."
    )
  }
  return(invisible(left))
}
