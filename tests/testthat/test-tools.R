# The scripts in tools/ are not part of the built package, so these tests run
# from the source tree only.
tools_script <- function(name) {
  path <- test_path("..", "..", "tools", name)
  skip_if_not(file.exists(path), "tools/ is not in the built package")
  return(path)
}

run_script <- function(path, args) {
  env <- new.env(parent = globalenv())
  env$commandArgs <- function(...) args
  sys.source(path, envir = env)
  return(env)
}

test_that("build-month.R downloads and builds every table of the month", {
  script <- tools_script("build-month.R")
  dir <- local_month_dir()
  requested <- NULL
  local_mocked_bindings(cnpj_download = function(month, tables, dir) {
    requested <<- tables
    return(data.frame(month = "2026-09", size = 10))
  })
  suppressMessages(run_script(script, c("2026-09", dir)))
  expect_identical(requested, all_tables)
  manifest <- utils::read.csv(file.path(dir, "evidence", "manifest.csv"))
  expect_setequal(manifest$table, all_tables)
})

test_that("spike.R downloads one file from the source and converts it", {
  script <- tools_script("spike.R")
  zip <- file.path(local_month_dir(), "2026-09", "Cnaes.zip")
  output <- withr::local_tempdir()
  request <- NULL
  local_mocked_bindings(
    cnpj_source_listing = function(path = "", ...) {
      return(data.frame(
        name = if (path == "") "2026-09" else c("Cnaes.zip", "Outros.zip"),
        size = if (path == "") NA else c(file.size(zip), 1000),
        directory = path == ""
      ))
    }
  )
  local_mocked_bindings(
    multi_download = function(urls, destfiles, ..., userpwd) {
      request <<- list(url = urls, userpwd = userpwd)
      file.copy(zip, destfiles, overwrite = TRUE)
      return(data.frame(success = TRUE, status_code = 200L, error = ""))
    },
    .package = "curl"
  )
  suppressMessages(
    run_script(script, c("2026-09", "Cnaes.zip", "cnaes", output))
  )
  expect_identical(
    request$url,
    cnpj_source_url("cnpj", "2026-09", "Cnaes.zip")
  )
  expect_identical(
    request$userpwd,
    paste0(empresasbr_source$share_token, ":")
  )
  expect_match(request$userpwd, "^.+:$")
  metrics <- utils::read.csv(file.path(output, "2026-09", "metrics.csv"))
  fixture <- readLines(test_path("fixtures", "cnaes.csv"))
  expect_equal(metrics$rows, length(fixture))
  # Only files of the package's tables count towards the month size.
  expect_equal(metrics$source_month_zip_bytes, file.size(zip))
})
