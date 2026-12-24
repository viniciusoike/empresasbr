# The ECF tax regime ZIPs, with the CSV fixture behind each entry. The
# CNPJs in the fixtures end in wrong check digits, so none belongs to a real
# company.
ecf_archives <- list(
  "entidades-lucro-arbitrado.zip" = c(
    "Lucro Arbitrado.csv" = "lucro_arbitrado.csv"
  ),
  "entidades-lucro-presumido.zip" = c(
    "Lucro Presumido 2023.csv" = "lucro_presumido_2023.csv",
    "Lucro Presumido 2024.csv" = "lucro_presumido_2024.csv"
  ),
  "entidades-lucro-real.zip" = c(
    "Lucro Real.csv" = "lucro_real.csv"
  )
)

# Builds a directory with the three ECF ZIPs, named and dated as in the source.
local_ecf_dir <- function(env = parent.frame()) {
  testthat::skip_if_not(nzchar(Sys.which("zip")), "zip is not installed")
  testthat::skip_if_not(nzchar(Sys.which("unzip")), "unzip is not installed")
  dir <- withr::local_tempdir(.local_envir = env)
  csv_dir <- withr::local_tempdir()
  for (archive in names(ecf_archives)) {
    entries <- ecf_archives[[archive]]
    csv <- file.path(csv_dir, names(entries))
    file.copy(test_path("fixtures", entries), csv)
    Sys.setFileTime(csv, as.POSIXct("2026-01-15 12:00:00"))
    utils::zip(file.path(dir, archive), csv, flags = "-jq0")
  }
  return(dir)
}

# Reads every entry of the ECF ZIPs as raw bytes, named by entry.
read_ecf_bytes <- function(dir) {
  bytes <- list()
  for (archive in names(ecf_archives)) {
    path <- file.path(dir, archive)
    entries <- utils::unzip(path, list = TRUE)
    for (i in seq_len(nrow(entries))) {
      con <- unz(path, entries$Name[[i]], open = "rb")
      bytes[[entries$Name[[i]]]] <- readBin(con, "raw", entries$Length[[i]])
      close(con)
    }
  }
  return(bytes)
}

# Reads every row of the ECF ZIPs as text, with the entry in `file`.
read_ecf_rows <- function(dir) {
  bytes <- read_ecf_bytes(dir)
  rows <- lapply(names(bytes), function(file) {
    data <- utils::read.csv(
      text = rawToChar(bytes[[file]]),
      colClasses = "character",
      quote = "",
      na.strings = character()
    )
    return(cbind(file = file, data))
  })
  return(do.call(rbind, rows))
}
