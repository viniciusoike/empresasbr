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

# The CRC-32 of each CSV in the archive, in its order and separated by spaces. It
# reads only the archive directory. It is `NA` if unzip cannot read the archive.
cnpj_zip_crc32 <- function(path) {
  unzip <- Sys.which("unzip")
  if (!nzchar(unzip)) {
    return(NA_character_)
  }
  # unzip reads more options from these variables, which can change the listing.
  options <- Sys.getenv(c("UNZIP", "UNZIPOPT"), unset = NA)
  options <- options[!is.na(options)]
  if (length(options) > 0L) {
    Sys.unsetenv(names(options))
    on.exit(do.call(Sys.setenv, as.list(options)))
  }
  listing <- suppressWarnings(system2(
    unzip,
    c("-vqq", shQuote(normalizePath(path, mustWork = TRUE))),
    stdout = TRUE,
    stderr = TRUE
  ))
  # With -qq, unzip leaves out the header and the comment of the archive.
  # The columns are length, method, size, ratio, date, time, CRC-32 and name.
  # Names may not be valid UTF-8, so the matches use bytes.
  entry <- paste0(
    "^ *[0-9]+ +[^ ]+ +[0-9]+ +-?[0-9]+% +[0-9-]+ +[0-9:]+ +",
    "([0-9a-f]{8}) .*$"
  )
  entries <- grep(entry, listing, value = TRUE, useBytes = TRUE)
  entries <- entries[!grepl("/$", entries, useBytes = TRUE)]
  if (!is.null(attr(listing, "status")) || length(entries) == 0L) {
    return(NA_character_)
  }
  return(paste(sub(entry, "\\1", entries, useBytes = TRUE), collapse = " "))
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
