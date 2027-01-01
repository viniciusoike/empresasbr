# The rows that cnpj_fetch() downloads. A request for the last bytes of a file
# gets HTTP status 500.
fetch_fixture <- function(env = parent.frame()) {
  httr2::local_mocked_responses(
    function(req) httr2::response(500L, url = req$url),
    env = env
  )
  dir <- withr::local_tempdir(.local_envir = env)
  file <- c("Empresas0.zip", "Empresas1.zip", "Cnaes.zip")
  return(data.frame(
    month = "2026-09",
    table = c("empresas", "empresas", "cnaes"),
    file = file,
    size = c(110, 120, 105),
    url = paste0(
      empresasbr_source$root,
      empresasbr_source$sources$cnpj$path,
      "2026-09/",
      file
    ),
    path = file.path(dir, file),
    modified = "2026-09-15T09:00:00Z"
  ))
}

# A source that lists two files of 2026-09, of different tables, and a
# directory where both are complete. `source` is "monthly" or "ecf". Tests
# replace the local copy of `file` with leave_file(), serve another version with
# serve_case(), and download with download_case(). Retries do not wait.
local_download_case <- function(
  source,
  bytes = zip_bytes(6000),
  env = parent.frame()
) {
  local_no_sleep(env = env)
  case <- new.env()
  case$server <- local_source_server(env = env)
  case$dir <- withr::local_tempdir(.local_envir = env)
  case$modified <- as.POSIXct("2026-09-15 09:00:00", tz = "UTC")
  if (source == "monthly") {
    case$folder <- "Dados/Cadastros/CNPJ/2026-09"
    case$local <- "2026-09"
    case$file <- "Cnaes.zip"
    case$table <- "cnaes"
    case$other_file <- "Paises.zip"
    case$other_table <- "paises"
  } else {
    case$folder <- ecf_folder
    case$local <- "ecf/2026-09"
    case$file <- "entidades-lucro-real.zip"
    case$table <- "regime_tributario"
    case$other_file <- imunes_archive
    case$other_table <- "imunes_isentas"
  }
  case$path <- file.path(case$dir, case$local, case$file)
  case$other_path <- file.path(case$dir, case$local, case$other_file)
  serve_case(case, bytes)
  serve_case(case, zip_bytes(5000, fill = 9), file = case$other_file)
  suppressMessages(cnpj_download(
    "2026-09",
    tables = c(case$table, case$other_table),
    dir = case$dir,
    max_tries = 1
  ))
  forget_requests(case$server)
  return(case)
}

serve_case <- function(
  case,
  bytes,
  modified = case$modified,
  file = case$file
) {
  return(serve_file(case$server, case$folder, file, bytes, modified))
}

# Overwrites the local copy of a file. It keeps the modified time of the
# source, unless `modified` gives another one.
leave_file <- function(
  case,
  bytes,
  modified = case$modified,
  file = case$file
) {
  path <- file.path(case$dir, case$local, file)
  writeBin(bytes, path)
  Sys.setFileTime(path, modified)
  return(invisible(path))
}

forget_requests <- function(server) {
  server$listings <- character()
  server$downloads <- server$downloads[0, ]
  server$ranges <- server$ranges[0, ]
  return(invisible(server))
}

# The number of bytes that httr2 requested.
requested_bytes <- function(server) {
  return(sum(server$ranges$last - server$ranges$first + 1))
}

# Runs cnpj_download() and returns what the user reads. `told` has the messages
# and the warnings as one string, and `error` the error message, or an empty
# vector.
download_case <- function(case, ..., tables = case$table) {
  error <- character()
  recorded <- record_conditions(tryCatch(
    cnpj_download("2026-09", tables = tables, dir = case$dir, ...),
    error = function(err) {
      error <<- gsub("[[:space:]]+", " ", conditionMessage(err))
      return(NULL)
    }
  ))
  return(list(
    files = recorded$value,
    told = paste(c(recorded$messages, recorded$warnings), collapse = " "),
    error = error
  ))
}

# Expects the user to be told that the package deleted a file.
expect_deletion <- function(result, file, info = NULL) {
  testthat::expect_match(result$told, file, fixed = TRUE, info = info)
  testthat::expect_match(result$told, "delet", ignore.case = TRUE, info = info)
  return(invisible(result))
}

# Expects a call to end with the file of the source and nothing left to do.
expect_downloaded <- function(case, result, info = NULL) {
  testthat::expect_identical(result$error, character(), info = info)
  source <- server_bytes(case$server, case$folder, case$file)
  testthat::expect_identical(file_bytes(case$path), source, info = info)
  expect_complete(case, info = paste0(info, ", next call"))
  return(invisible(result))
}

# Expects a call to request only the listing and to keep the local file.
expect_complete <- function(case, info = NULL) {
  forget_requests(case$server)
  bytes <- file_bytes(case$path)
  result <- download_case(case, max_tries = 1)
  testthat::expect_identical(result$error, character(), info = info)
  testthat::expect_length(case$server$listings, 1)
  testthat::expect_identical(nrow(case$server$downloads), 0L, info = info)
  testthat::expect_identical(nrow(case$server$ranges), 0L, info = info)
  testthat::expect_identical(file_bytes(case$path), bytes, info = info)
  return(invisible(result))
}

# Retries wait with Sys.sleep().
local_no_sleep <- function(env = parent.frame()) {
  testthat::local_mocked_bindings(
    Sys.sleep = function(time) invisible(NULL),
    .package = "base",
    .env = env
  )
  return(invisible(NULL))
}

# Makes `~` a temporary folder and returns its path.
local_home <- function(env = parent.frame()) {
  skip_on_os("windows")
  home <- withr::local_tempdir(.local_envir = env)
  withr::local_envvar(HOME = home, .local_envir = env)
  skip_if_not(path.expand("~") == home, "R does not read HOME again")
  return(home)
}
