root_listing <- data.frame(
  name = c("CNPJ", "2026-08", "2026-09", "temp", "LEIAME.pdf"),
  size = c(NA, NA, NA, NA, 100),
  directory = c(TRUE, TRUE, TRUE, TRUE, FALSE)
)

month_listing <- data.frame(
  name = c(
    "2026-09",
    "Empresas0.zip",
    "Empresas1.zip",
    "Cnaes.zip",
    "Simples.zip",
    "Outros.zip"
  ),
  size = c(NA, 10, 20, 5, 7, 3),
  directory = c(TRUE, FALSE, FALSE, FALSE, FALSE, FALSE)
)

mock_source <- function(env = parent.frame()) {
  paths <- character()
  local_mocked_bindings(
    cnpj_source_listing = function(path = "", ...) {
      paths <<- c(paths, path)
      if (identical(path, "")) {
        return(root_listing)
      }
      if (!sub("/$", "", path) %in% root_listing$name) {
        cli::cli_abort("HTTP 404", class = "empresasbr_source_not_found")
      }
      return(month_listing)
    },
    .env = env
  )
  return(function() paths)
}

# Fake curl::multi_download(). `target(call, file)` returns the size each
# destination file should reach on that call; `NA` simulates a transport
# failure that leaves the file untouched.
mock_curl <- function(target, env = parent.frame()) {
  calls <- list()
  local_mocked_bindings(
    multi_download = function(urls, destfiles, ...) {
      calls[[length(calls) + 1L]] <<- list(
        urls = urls,
        destfiles = destfiles,
        options = list(...)
      )
      success <- logical()
      for (path in destfiles) {
        size <- target(length(calls), basename(path))
        success <- c(success, !is.na(size))
        if (!is.na(size)) {
          old <- if (file.exists(path)) file.size(path) else 0
          con <- file(path, "ab")
          writeBin(raw(size - old), con)
          close(con)
        }
      }
      return(data.frame(
        success = success,
        status_code = ifelse(success, 200L, NA_integer_),
        destfile = destfiles,
        error = ifelse(success, NA_character_, "Timeout was reached")
      ))
    },
    .package = "curl",
    .env = env
  )
  return(function() calls)
}

full_size <- function(call, file) {
  return(month_listing$size[month_listing$name == file])
}

test_that("snapshot paths hide Windows and Unix separators", {
  dir <- "C:\\Users\\runner\\Temp/folder"
  transform <- hide_dir(dir)
  expect_identical(
    transform("Downloaded to 'C:/Users/runner/Temp/folder/2026-09'."),
    "Downloaded to '<dir>/2026-09'."
  )
  expect_identical(
    transform("Downloaded to 'C:\\Users\\runner\\Temp/folder/2026-09'."),
    "Downloaded to '<dir>/2026-09'."
  )
})

test_that("cnpj_months() lists monthly folders in order", {
  mock_source()
  expect_identical(cnpj_months(), c("2026-08", "2026-09"))
})

test_that("cnpj_months() rejects a listing without months", {
  local_mocked_bindings(
    cnpj_source_listing = function(...) root_listing[c(1, 4), ]
  )
  expect_snapshot(error = TRUE, cnpj_months())
})

test_that("cnpj_files() resolves the latest month and maps tables", {
  paths <- mock_source()
  files <- cnpj_files()
  expect_identical(paths(), c("", "2026-09/"))
  expect_named(files, c("month", "table", "file", "size", "url"))
  expect_identical(files$month, rep("2026-09", 5))
  expect_identical(
    files$table,
    c("empresas", "empresas", "cnaes", "simples", NA_character_)
  )
  expect_identical(
    files$file,
    c(
      "Empresas0.zip",
      "Empresas1.zip",
      "Cnaes.zip",
      "Simples.zip",
      "Outros.zip"
    )
  )
  expect_equal(files$size, c(10, 20, 5, 7, 3))
  expect_identical(
    files$url[[1]],
    paste0(
      empresasbr_source$root,
      empresasbr_source$sources$cnpj$path,
      "2026-09/Empresas0.zip"
    )
  )
})

test_that("cnpj_files() lists an explicit month without the root listing", {
  paths <- mock_source()
  expect_identical(unique(cnpj_files("2026-08")$month), "2026-08")
  expect_identical(paths(), "2026-08/")
})

test_that("cnpj_files() validates the month", {
  mock_source()
  expect_snapshot(error = TRUE, cnpj_files("2026-9"))
  expect_snapshot(error = TRUE, cnpj_files(c("2026-08", "2026-09")))
  expect_snapshot(error = TRUE, cnpj_files("2020-01"))
})

test_that("cnpj_download() validates tables before network calls", {
  paths <- mock_source()
  expect_snapshot(error = TRUE, cnpj_download())
  expect_snapshot(error = TRUE, cnpj_download(tables = "clientes"))
  expect_snapshot(error = TRUE, cnpj_download(tables = character()))
  expect_length(paths(), 0)
})

test_that("cnpj_download() passes max_tries to the download loop", {
  mock_source()
  mock_curl(function(call, file) NA)
  dir <- withr::local_tempdir()
  expect_snapshot(error = TRUE, cnpj_download(tables = "cnaes", max_tries = 0))
  err <- tryCatch(
    suppressMessages(
      cnpj_download(tables = "cnaes", dir = dir, max_tries = 1)
    ),
    error = identity
  )
  expect_match(conditionMessage(err), "after 1 attempt")
})

test_that("cnpj_download() stores files by month and skips complete ones", {
  mock_source()
  calls <- mock_curl(full_size)
  dir <- withr::local_tempdir()
  month_dir <- file.path(dir, "2026-09")
  dir.create(month_dir)
  writeBin(raw(10), file.path(month_dir, "Empresas0.zip"))

  expect_snapshot(
    files <- cnpj_download(tables = c("empresas", "cnaes"), dir = dir),
    transform = hide_dir(dir)
  )
  expect_identical(files$table, c("empresas", "empresas", "cnaes"))
  listing <- utils::read.csv(file.path(month_dir, "files.csv"))
  expect_named(listing, c("table", "file", "size"))
  expect_identical(listing$file, month_listing$name[-1])
  expect_identical(files$path, file.path(month_dir, files$file))
  expect_equal(unname(file.size(files$path)), c(10, 20, 5))

  expect_length(calls(), 1)
  call <- calls()[[1]]
  expect_identical(basename(call$destfiles), c("Empresas1.zip", "Cnaes.zip"))
  expect_identical(
    call$urls,
    paste0(
      empresasbr_source$root,
      empresasbr_source$sources$cnpj$path,
      "2026-09/",
      c("Empresas1.zip", "Cnaes.zip")
    )
  )
  expect_true(call$options$resume)
  expect_true(call$options$failonerror)
  expect_identical(
    call$options$userpwd,
    paste0(empresasbr_source$share_token, ":")
  )
})

test_that("cnpj_download() requests only Simples.zip and updates the listing", {
  mock_source()
  calls <- mock_curl(full_size)
  dir <- withr::local_tempdir()
  month_dir <- file.path(dir, "2026-09")
  dir.create(month_dir)
  # Version 0.1.0 wrote Simples.zip with an empty table.
  utils::write.csv(
    data.frame(
      table = c("empresas", "empresas", "cnaes", NA, NA),
      file = month_listing$name[-1],
      size = month_listing$size[-1]
    ),
    file.path(month_dir, "files.csv"),
    row.names = FALSE
  )

  files <- suppressMessages(cnpj_download(tables = "simples", dir = dir))
  expect_identical(files$table, "simples")
  expect_identical(files$file, "Simples.zip")
  expect_identical(files$path, file.path(month_dir, "Simples.zip"))
  expect_equal(file.size(files$path), 7)
  expect_length(calls(), 1)
  expect_identical(calls()[[1]]$destfiles, files$path)
  expect_identical(
    calls()[[1]]$urls,
    cnpj_source_url("cnpj", "2026-09", "Simples.zip")
  )
  expect_setequal(list.files(month_dir), c("Simples.zip", "files.csv"))

  listing <- utils::read.csv(file.path(month_dir, "files.csv"))
  expect_identical(listing$file, month_listing$name[-1])
  expect_identical(
    listing$table,
    c("empresas", "empresas", "cnaes", "simples", NA)
  )
})

test_that("cnpj_download() does not call curl when the month is complete", {
  mock_source()
  calls <- mock_curl(full_size)
  dir <- withr::local_tempdir()
  dir.create(file.path(dir, "2026-09"))
  writeBin(raw(5), file.path(dir, "2026-09", "Cnaes.zip"))
  expect_snapshot(
    cnpj_download(month = "2026-09", tables = "cnaes", dir = dir),
    transform = hide_dir(dir)
  )
  expect_length(calls(), 0)
})

test_that("cnpj_download() uses the user cache directory by default", {
  withr::local_options(empresasbr.cache_dir = NULL)
  expect_identical(
    cnpj_cache_dir(),
    tools::R_user_dir("empresasbr", which = "cache")
  )
  mock_source()
  mock_curl(full_size)
  dir <- withr::local_tempdir()
  local_mocked_bindings(cnpj_cache_dir = function() dir)
  files <- suppressMessages(cnpj_download(tables = "cnaes"))
  expect_identical(files$path, file.path(dir, "2026-09", "Cnaes.zip"))
})

test_that("the empresasbr.cache_dir option sets the default directory", {
  dir <- withr::local_tempdir()
  withr::local_options(empresasbr.cache_dir = dir)
  expect_identical(cnpj_cache_dir(), dir)
  mock_source()
  mock_curl(full_size)
  files <- suppressMessages(cnpj_download(tables = "cnaes"))
  expect_identical(files$path, file.path(dir, "2026-09", "Cnaes.zip"))
})

test_that("an invalid empresasbr.cache_dir option is rejected", {
  withr::local_options(empresasbr.cache_dir = c("a", "b"))
  expect_snapshot(error = TRUE, cnpj_cache_dir())
})

test_that("incomplete files resume on the next attempt", {
  calls <- mock_curl(function(call, file) {
    size <- full_size(call, file)
    if (call == 1L && file == "Empresas1.zip") {
      return(size / 2)
    }
    return(size)
  })
  files <- fetch_fixture()
  expect_snapshot(
    cnpj_fetch(files, backoff = function(n) 0),
    transform = function(x) {
      gsub(dirname(files$path[[1]]), "<dir>", x, fixed = TRUE)
    }
  )
  expect_length(calls(), 2)
  expect_identical(basename(calls()[[2]]$destfiles), "Empresas1.zip")
  expect_equal(unname(file.size(files$path)), files$size)
})

test_that("downloads fail after the last attempt and keep partial files", {
  mock_curl(function(call, file) full_size(call, file) - 1)
  files <- fetch_fixture()
  expect_snapshot(
    error = TRUE,
    cnpj_fetch(files, max_tries = 2, backoff = function(n) 0),
    transform = function(x) {
      gsub(dirname(files$path[[1]]), "<dir>", x, fixed = TRUE)
    }
  )
  expect_equal(unname(file.size(files$path)), files$size - 1)
})

test_that("download failures report the last transport error", {
  mock_curl(function(call, file) NA)
  files <- fetch_fixture()
  err <- tryCatch(
    suppressMessages(cnpj_fetch(files, max_tries = 1)),
    error = identity
  )
  expect_match(conditionMessage(err), "Last error: Timeout was reached")
  expect_false(any(file.exists(files$path)))
})

test_that("files larger than the listing stop the download", {
  calls <- mock_curl(full_size)
  files <- fetch_fixture()
  writeBin(raw(99), files$path[[1]])
  expect_snapshot(
    error = TRUE,
    cnpj_fetch(files, backoff = function(n) 0),
    transform = function(x) {
      gsub(dirname(files$path[[1]]), "<dir>", x, fixed = TRUE)
    }
  )
  expect_length(calls(), 0)
})
