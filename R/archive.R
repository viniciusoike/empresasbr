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

# Checks the archive and returns its single entry, which the build reads with
# unz() instead of extracting it to disk.
cnpj_zip_entry <- function(path) {
  cnpj_check_archive(path)
  entries <- utils::unzip(path, list = TRUE)$Name
  entries <- entries[!grepl("/$", entries)]
  if (length(entries) != 1L) {
    cli::cli_abort("{.path {path}} must contain exactly one CSV entry.")
  }
  return(entries)
}
