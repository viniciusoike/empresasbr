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

ecf_folder <- "Dados/Obrigacoes_Acessorias/ECF"
ecf_url <- paste0(empresasbr_source$root, ecf_folder, "/")
ecf_header <-
  "ano,cnpj,cnpj_da_scp,forma_de_tributacao,quantidade_de_escrituracoes"

# A source server with the ECF folder. The newest `entidades-*.zip` is Imunes e
# Isentas, which the package does not read yet, from December 2026. As in the
# source, the folder also holds a file and folders of other kinds; here they
# are newer than every ZIP. With `zipped = FALSE`, the Lucro ZIPs are short
# sequences of bytes, for tests that only download them.
local_ecf_server <- function(zipped = TRUE, env = parent.frame()) {
  server <- local_source_server(env = env)
  if (zipped) {
    dir <- local_ecf_dir()
    for (archive in names(ecf_archives)) {
      serve_ecf(server, archive, file_bytes(file.path(dir, archive)))
    }
  } else {
    for (i in seq_along(ecf_archives)) {
      serve_ecf(server, names(ecf_archives)[[i]], rep(as.raw(i), 100 * i))
    }
  }
  serve_ecf(
    server,
    "entidades-imunes-e-isentas.zip",
    raw(50),
    "2026-12-08 14:20:30"
  )
  serve_ecf(
    server,
    "renuncia-irpj-csll-ecf.csv",
    raw(70),
    "2027-02-03 10:00:00"
  )
  for (folder in c(
    "entidades-regime-tributario-dicionarios",
    "imunes-e-isentas-portaria-319"
  )) {
    path <- file.path(server$root, ecf_folder, folder)
    dir.create(path)
    Sys.setFileTime(path, as.POSIXct("2027-03-04 10:00:00", tz = "UTC"))
  }
  return(server)
}

serve_ecf <- function(server, name, bytes, modified = "2026-03-13 18:05:10") {
  return(serve_file(server, ecf_folder, name, bytes, modified))
}

# Replaces an ECF archive in the server. `entries` holds the text of each CSV,
# named by its name inside the ZIP.
serve_ecf_zip <- function(server, archive, entries, modified) {
  dir <- withr::local_tempdir()
  csv <- file.path(dir, names(entries))
  for (i in seq_along(entries)) {
    writeBin(charToRaw(entries[[i]]), csv[[i]])
  }
  zip <- file.path(dir, archive)
  utils::zip(zip, csv, flags = "-jq0")
  return(serve_ecf(server, archive, file_bytes(zip), modified))
}

# The text of a CSV with the ECF header.
ecf_csv <- function(..., eol = "\n") {
  return(paste0(c(ecf_header, ...), eol, collapse = ""))
}

fixture_text <- function(file) {
  return(rawToChar(file_bytes(test_path("fixtures", file))))
}

# Adds the ZIPs of one month to a source server.
serve_month <- function(server, month, files = fixture_archives) {
  dir <- local_month_dir(month)
  for (file in files) {
    serve_file(
      server,
      file.path("Dados/Cadastros/CNPJ", month),
      file,
      file_bytes(file.path(dir, month, file)),
      paste0(month, "-15 09:00:00")
    )
  }
  return(invisible(server))
}

download_ecf <- function(dir, ...) {
  return(suppressMessages(
    cnpj_download(tables = "regime_tributario", dir = dir, ...)
  ))
}

# The fixtures repeat keys across files, so every build of them warns.
build_ecf <- function(dir, ...) {
  return(suppressWarnings(suppressMessages(
    cnpj_build(tables = "regime_tributario", dir = dir, ...)
  )))
}

# Downloads and builds two snapshots. The older one, 2026-10, has a single row
# in Lucro Real, for a company that is not in the newer one, 2026-12.
local_two_snapshots <- function(env = parent.frame()) {
  server <- local_ecf_server()
  imunes <- server_bytes(server, ecf_folder, "entidades-imunes-e-isentas.zip")
  real <- server_bytes(server, ecf_folder, "entidades-lucro-real.zip")
  dir <- withr::local_tempdir(.local_envir = env)
  serve_ecf(
    server,
    "entidades-imunes-e-isentas.zip",
    imunes,
    "2026-10-05 08:00:00"
  )
  serve_ecf_zip(
    server,
    "entidades-lucro-real.zip",
    list("Lucro Real.csv" = ecf_csv("2023,99.000.099/0001-00,0,LUCRO REAL,1")),
    "2026-09-01 08:00:00"
  )
  download_ecf(dir)
  build_ecf(dir)
  serve_ecf(server, "entidades-lucro-real.zip", real, "2026-12-01 08:00:00")
  serve_ecf(
    server,
    "entidades-imunes-e-isentas.zip",
    imunes,
    "2026-12-08 14:20:30"
  )
  download_ecf(dir)
  build_ecf(dir)
  return(dir)
}

sort_ecf <- function(rows) {
  rows <- as.data.frame(rows)
  rows <- rows[do.call(order, c(unname(as.list(rows)), method = "radix")), ]
  rownames(rows) <- NULL
  return(rows)
}

# The rows expected from the ECF fixtures, optionally of some CSVs only, as the
# build should store them.
expected_ecf_rows <- function(entries = NULL) {
  rows <- read_ecf_rows(local_ecf_dir())
  if (!is.null(entries)) {
    rows <- rows[rows$file %in% entries, ]
  }
  rows$file <- NULL
  rows$ano <- as.integer(rows$ano)
  rows$quantidade_de_escrituracoes <- as.integer(
    rows$quantidade_de_escrituracoes
  )
  return(sort_ecf(rows))
}

# The cnpj_download() calls that an error message suggests.
hinted_downloads <- function(err) {
  text <- conditionMessage(err)
  return(regmatches(text, gregexpr("cnpj_download\\([^`\n]*\\)", text))[[1]])
}

# Runs a suggested call as a user would, on the directory of the test.
run_hint <- function(hint, dir) {
  call <- str2lang(hint)
  call$dir <- dir
  return(suppressMessages(eval(call)))
}
