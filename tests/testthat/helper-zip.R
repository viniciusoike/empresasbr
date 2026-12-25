# Builds a ZIP of exactly `size` bytes, with one stored entry that repeats the
# byte `fill`. Two versions of a file may thus have the same size and different
# contents. With `descriptor = TRUE`, the CRC-32 and the sizes in the local
# header are zero and follow the data instead, as in the ECF files. With
# `zip64 = TRUE`, the end of the file has a ZIP64 directory, and the usual end
# record does not give the position of the entries. `comment` holds the bytes of
# the ZIP comment, which is the last part of the file.
zip_bytes <- function(
  size,
  fill = 1,
  descriptor = FALSE,
  zip64 = FALSE,
  comment = raw()
) {
  name <- charToRaw("F")
  overhead <- 98 +
    2 * length(name) +
    16 * descriptor +
    76 * zip64 +
    length(comment)
  stopifnot(size >= overhead)
  data <- rep(as.raw(fill), size - overhead)
  sums <- c(crc32(data), little_endian(rep(length(data), 2), 4))
  # The version of the format, the flags, the method (stored), and the time.
  entry <- little_endian(
    c(if (zip64) 45 else 20, if (descriptor) 8 else 0, 0, 18432, 23855),
    2
  )
  local <- c(
    zip_signature(3, 4),
    entry,
    if (descriptor) raw(12) else sums,
    little_endian(c(length(name), 0), 2),
    name,
    data,
    if (descriptor) c(zip_signature(7, 8), sums)
  )
  directory <- c(
    zip_signature(1, 2),
    little_endian(20, 2),
    entry,
    sums,
    little_endian(c(length(name), 0, 0, 0, 0), 2),
    # The attributes and the position of the local header.
    raw(8),
    name
  )
  position <- little_endian(c(length(directory), length(local)), 4)
  count <- little_endian(c(1, 1), 2)
  zip64_end <- NULL
  if (zip64) {
    position <- as.raw(rep(0xff, 8))
    count <- as.raw(rep(0xff, 4))
    zip64_end <- c(
      zip_signature(6, 6),
      little_endian(44, 8),
      little_endian(c(45, 45), 2),
      raw(8),
      little_endian(c(1, 1, length(directory), length(local)), 8),
      zip_signature(6, 7),
      raw(4),
      little_endian(length(local) + length(directory), 8),
      little_endian(1, 4)
    )
  }
  end <- c(
    zip_signature(5, 6),
    raw(4),
    count,
    position,
    little_endian(length(comment), 2),
    comment
  )
  return(c(local, directory, zip64_end, end))
}

zip_signature <- function(...) {
  return(c(charToRaw("PK"), as.raw(c(...))))
}

little_endian <- function(values, width) {
  bytes <- lapply(values, function(value) {
    return(as.raw((value %/% 256^(seq_len(width) - 1)) %% 256))
  })
  return(unlist(bytes))
}

# A gzip file ends with the CRC-32 of its contents and their size, in 4 bytes
# each.
crc32 <- function(bytes) {
  path <- withr::local_tempfile()
  con <- gzfile(path, "wb")
  writeBin(bytes, con)
  close(con)
  return(utils::head(utils::tail(file_bytes(path), 8), 4))
}

# The beginning of one version of a file joined to the end of another, as when
# a download resumes after the source replaced the file.
splice_bytes <- function(old, new, at) {
  return(c(old[seq_len(at)], new[(at + 1):length(new)]))
}

# A maintenance page of exactly `size` bytes.
html_page <- function(size) {
  text <- charToRaw("<!DOCTYPE html><html><body>Em manutencao</body></html>")
  stopifnot(size >= length(text))
  return(c(text, rep(charToRaw("\n"), size - length(text))))
}
