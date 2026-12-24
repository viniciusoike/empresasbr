cnpj_check_archive <- function(path) {
  unzip <- Sys.which("unzip")
  if (!nzchar(unzip)) {
    cli::cli_abort("Install the unzip command to validate ZIP integrity.")
  }
  result <- suppressWarnings(system2(
    unzip,
    c("-t", shQuote(normalizePath(path, mustWork = TRUE))),
    stdout = TRUE,
    stderr = TRUE
  ))
  status <- attr(result, "status")
  if (!is.null(status) && status != 0L) {
    cli::cli_abort(
      "The ZIP failed its integrity check (unzip exit status {status}); keep the archive for inspection.",
      parent = simpleError(paste(result, collapse = "\n"))
    )
  }
  return(invisible(path))
}

# Checks the archive and returns its CSV entries, which the build reads with
# unz() instead of extracting them to disk. Most archives hold a single entry.
cnpj_zip_entry <- function(path, multiple = FALSE) {
  cnpj_check_archive(path)
  entries <- utils::unzip(path, list = TRUE)$Name
  entries <- entries[!grepl("/$", entries)]
  if (multiple && length(entries) == 0L) {
    cli::cli_abort("{.path {path}} has no CSV entries.")
  }
  if (!multiple && length(entries) != 1L) {
    cli::cli_abort("{.path {path}} must contain exactly one CSV entry.")
  }
  return(entries)
}

# Stops when the first line of a CSV is not the list of schema columns.
cnpj_check_header <- function(path, entries, table, delimiter) {
  columns <- cnpj_schema(table)$column
  for (entry in entries) {
    csv <- unz(path, entry, open = "rt")
    header <- tryCatch(
      readLines(csv, n = 1L, warn = FALSE),
      finally = close(csv)
    )
    if (!identical(header, paste(columns, collapse = delimiter))) {
      cli::cli_abort(c(
        "The header of {.file {entry}} in {.file {basename(path)}} does not match the {.val {table}} columns.",
        x = "Found: {.val {header}}.",
        i = "Expected: {.field {columns}}. The source layout may have changed."
      ))
    }
  }
  return(invisible(entries))
}
