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
      c(
        "{.file {basename(path)}} failed its integrity check (unzip exit status {status}).",
        i = "Delete {.path {path}} and run {.fn cnpj_download} to download it again."
      ),
      parent = simpleError(paste(result, collapse = "\n"))
    )
  }
  return(invisible(path))
}

# The two checks below read a few bytes of a file, so cnpj_download() can run
# them on every file. They return TRUE only when the file is certainly wrong. A
# file that cannot be read is not.
cnpj_not_zip <- function(path) {
  size <- min(cnpj_file_size(path), 4)
  start <- cnpj_read_bytes(path, 0, size)
  # A partial file may have fewer bytes than the signature.
  signature <- cnpj_zip_signature(3, 4)[seq_len(size)]
  return(!is.null(start) && !identical(start, signature))
}

# Compares the CRC-32 at the start of a complete ZIP with the one at its end.
# They differ when a download resumed one version on top of another.
cnpj_zip_damaged <- function(path) {
  size <- cnpj_file_size(path)
  # The end record has 22 bytes and a comment of up to 65,535 bytes.
  tail_size <- min(size, 65557)
  tail <- cnpj_read_bytes(path, size - tail_size, tail_size)
  if (is.null(tail)) {
    return(FALSE)
  }
  end <- grepRaw(cnpj_zip_signature(5, 6), tail, fixed = TRUE, all = TRUE)
  end <- end[end + 21 <= tail_size]
  if (length(end) == 0L) {
    return(TRUE)
  }
  # The signature can also occur in the data or in the comment. The end record
  # is the first one whose comment stops at the end of the file.
  comment_size <- vapply(
    end,
    function(i) sum(as.integer(tail[i + 20:21]) * c(1, 256)),
    numeric(1)
  )
  end <- end[end + 21 + comment_size == tail_size]
  if (length(end) == 0L) {
    return(FALSE)
  }
  end <- tail[end[[1L]] + 0:21]

  # In the ZIP64 format, the real position is in another record.
  zip64 <- 2^32 - 1
  directory_offset <- cnpj_read_uint32(end, 16)
  if (directory_offset == zip64) {
    return(FALSE)
  }
  if (directory_offset + 46 > size) {
    return(TRUE)
  }
  directory <- cnpj_read_bytes(path, directory_offset, 46)
  if (is.null(directory)) {
    return(FALSE)
  }
  if (!identical(directory[1:4], cnpj_zip_signature(1, 2))) {
    return(TRUE)
  }

  local_offset <- cnpj_read_uint32(directory, 42)
  if (local_offset == zip64) {
    return(FALSE)
  }
  if (local_offset + 30 > size) {
    return(TRUE)
  }
  local <- cnpj_read_bytes(path, local_offset, 30)
  if (is.null(local)) {
    return(FALSE)
  }
  if (!identical(local[1:4], cnpj_zip_signature(3, 4))) {
    return(TRUE)
  }
  # The ECF files have zeros here and the CRC-32 after the data.
  local_crc <- cnpj_read_uint32(local, 14)
  return(local_crc != 0 && local_crc != cnpj_read_uint32(directory, 16))
}

cnpj_zip_signature <- function(...) {
  return(c(charToRaw("PK"), as.raw(c(...))))
}

# Returns NULL unless it reads all `n` bytes. `offset` counts from zero.
cnpj_read_bytes <- function(path, offset, n) {
  bytes <- tryCatch(
    suppressWarnings({
      con <- file(path, "rb")
      on.exit(close(con))
      seek(con, offset)
      readBin(con, "raw", n)
    }),
    error = function(err) NULL
  )
  if (length(bytes) != n) {
    return(NULL)
  }
  return(bytes)
}

# Reads a little-endian integer as a double, because positions in files over
# 2 GB do not fit in an R integer. `offset` counts from zero.
cnpj_read_uint32 <- function(bytes, offset) {
  return(sum(as.integer(bytes[offset + 1:4]) * 256^(0:3)))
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
