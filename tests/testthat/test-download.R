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

# ECF snapshots --------------------------------------------------------------

test_that("the ECF tables download into a dated snapshot", {
  server <- local_ecf_server(zipped = FALSE)
  dir <- withr::local_tempdir()
  files <- download_ecf(dir)

  # The newest `entidades-*.zip` is Imunes e Isentas, of 2026-12, which is not
  # downloaded here. The CSV and the folders of 2027 do not count.
  snapshot_dir <- file.path(dir, "ecf", "2026-12")
  expect_identical(list.files(dir), "ecf")
  expect_identical(list.files(file.path(dir, "ecf")), "2026-12")
  expect_setequal(
    list.files(snapshot_dir),
    c(names(ecf_archives), "files.csv")
  )
  for (archive in names(ecf_archives)) {
    expect_identical(
      file_bytes(file.path(snapshot_dir, archive)),
      server_bytes(server, ecf_folder, archive)
    )
  }

  expect_identical(unique(server$listings), paste0(ecf_folder, "/"))
  expect_setequal(server$downloads$url, paste0(ecf_url, names(ecf_archives)))
  expect_identical(nrow(server$downloads), 3L)
  expect_true(server$options$failonerror)
  expect_identical(
    server$options$userpwd,
    paste0(empresasbr_source$share_token, ":")
  )

  files <- files[order(files$file), ]
  expect_identical(files$month, rep("2026-12", 3))
  expect_identical(files$table, rep("regime_tributario", 3))
  expect_identical(files$file, names(ecf_archives))
  expect_equal(files$size, c(100, 200, 300))
  expect_identical(files$url, paste0(ecf_url, names(ecf_archives)))
  expect_identical(files$path, file.path(snapshot_dir, names(ecf_archives)))
})

test_that("files.csv of a snapshot lists the ECF folder with modified times", {
  local_ecf_server(zipped = FALSE)
  dir <- withr::local_tempdir()
  download_ecf(dir)
  listing <- utils::read.csv(file.path(dir, "ecf", "2026-12", "files.csv"))
  expect_named(listing, c("table", "file", "size", "modified"))
  listing <- listing[order(listing$file), ]
  expect_identical(
    listing$file,
    c(
      "entidades-imunes-e-isentas.zip",
      names(ecf_archives),
      "renuncia-irpj-csll-ecf.csv"
    )
  )
  expect_identical(
    listing$table,
    c("imunes_isentas", rep("regime_tributario", 3), NA)
  )
  expect_equal(listing$size, c(50, 100, 200, 300, 70))
  # The column may use any text format, as long as it reads back as UTC.
  modified <- as.POSIXct(
    sub("(Z|[+]00:?00| UTC| GMT)$", "", listing$modified),
    tz = "UTC",
    tryFormats = c(
      "%Y-%m-%dT%H:%M:%OS",
      "%Y-%m-%d %H:%M:%OS",
      "%a, %d %b %Y %H:%M:%S"
    )
  )
  expect_equal(
    modified,
    as.POSIXct(
      c(
        "2026-12-08 14:20:30",
        rep("2026-03-13 18:05:10", 3),
        "2027-02-03 10:00:00"
      ),
      tz = "UTC"
    )
  )
})

test_that("cnpj_download() requests only the ZIP of immune and exempt entities", {
  server <- local_ecf_server()
  dir <- withr::local_tempdir()
  files <- download_ecf(dir, tables = "imunes_isentas")

  snapshot_dir <- file.path(dir, "ecf", "2026-12")
  path <- file.path(snapshot_dir, imunes_archive)
  bytes <- server_bytes(server, ecf_folder, imunes_archive)
  expect_identical(
    files,
    data.frame(
      month = "2026-12",
      table = "imunes_isentas",
      file = "entidades-imunes-e-isentas.zip",
      size = as.numeric(length(bytes)),
      url = paste0(ecf_url, "entidades-imunes-e-isentas.zip"),
      path = path
    )
  )
  expect_identical(server$downloads$url, files$url)
  expect_identical(unique(server$listings), paste0(ecf_folder, "/"))
  expect_identical(list.files(dir), "ecf")
  expect_identical(list.files(file.path(dir, "ecf")), "2026-12")
  expect_setequal(list.files(snapshot_dir), c(imunes_archive, "files.csv"))
  expect_identical(file_bytes(path), bytes)
})

test_that("the ZIPs of both ECF tables go to the same snapshot", {
  server <- local_ecf_server()
  archives <- c(imunes_archive, names(ecf_archives))
  tables <- c("imunes_isentas", rep("regime_tributario", 3))

  # In one call.
  dir <- withr::local_tempdir()
  files <- download_ecf(dir, tables = c("regime_tributario", "imunes_isentas"))
  files <- files[order(files$file), ]
  expect_identical(files$file, archives)
  expect_identical(files$table, tables)
  expect_identical(
    files$path,
    file.path(dir, "ecf", "2026-12", archives)
  )
  expect_setequal(server$downloads$file, archives)
  expect_identical(nrow(server$downloads), 4L)
  expect_equal(file.size(files$path), files$size)

  # One table after the other, without repeating a download.
  server$downloads <- server$downloads[0, ]
  dir <- withr::local_tempdir()
  download_ecf(dir)
  download_ecf(dir, tables = "imunes_isentas")
  expect_identical(nrow(server$downloads), 4L)
  expect_identical(list.files(file.path(dir, "ecf")), "2026-12")
  expect_setequal(
    list.files(file.path(dir, "ecf", "2026-12")),
    c(archives, "files.csv")
  )
})

test_that("an entidades ZIP without a table still dates the snapshot", {
  server <- local_ecf_server(zipped = FALSE)
  serve_ecf(server, "entidades-outras.zip", raw(30), "2027-01-20 09:00:00")
  dir <- withr::local_tempdir()
  files <- download_ecf(dir, tables = c("regime_tributario", "imunes_isentas"))
  expect_identical(unique(files$month), "2027-01")
  expect_false("entidades-outras.zip" %in% server$downloads$file)
  listing <- utils::read.csv(file.path(dir, "ecf", "2027-01", "files.csv"))
  expect_identical(
    listing$table[listing$file == "entidades-outras.zip"],
    NA_character_
  )
})

test_that("the snapshot label is the month in UTC", {
  server <- local_ecf_server(zipped = FALSE)
  serve_ecf(
    server,
    "entidades-lucro-real.zip",
    raw(10),
    "2027-01-01 01:30:00"
  )
  dir <- withr::local_tempdir()
  # Still 2026 in Brazil.
  withr::local_timezone("America/Sao_Paulo")
  expect_identical(unique(download_ecf(dir)$month), "2027-01")
  expect_identical(list.files(file.path(dir, "ecf")), "2027-01")
})

test_that("modified times are read in any locale", {
  locale <- "pt_BR.UTF-8"
  available <- withr::with_locale(
    c(LC_TIME = "C"),
    suppressWarnings(nzchar(Sys.setlocale("LC_TIME", locale)))
  )
  skip_if_not(available, "the pt_BR locale is not installed")
  local_ecf_server(zipped = FALSE)
  withr::local_locale(c(LC_TIME = locale))
  dir <- withr::local_tempdir()
  # December is "dez" in Portuguese, but "Dec" in the listing.
  expect_identical(unique(download_ecf(dir)$month), "2026-12")
})

test_that("cnpj_download() accepts only the current snapshot", {
  server <- local_ecf_server(zipped = FALSE)
  dir <- withr::local_tempdir()
  for (month in c("2026-10", "2027-02")) {
    err <- tryCatch(download_ecf(dir, month = month), error = identity)
    expect_s3_class(err, "error")
    expect_match(conditionMessage(err), "2026-12", info = month)
    # cnpj_months() lists the months of the other source.
    expect_no_match(conditionMessage(err), "cnpj_months")
    expect_identical(nrow(server$downloads), 0L)
    expect_false(dir.exists(file.path(dir, "ecf", month)))
    for (hint in hinted_downloads(err)) {
      expect_no_error(run_hint(hint, withr::local_tempdir()))
    }
    server$downloads <- server$downloads[0, ]
  }
  files <- download_ecf(dir, month = "2026-12")
  expect_identical(files$month, rep("2026-12", 3))
  expect_identical(nrow(server$downloads), 3L)
})

test_that("cnpj_download() rejects an invalid snapshot before network calls", {
  server <- local_ecf_server(zipped = FALSE)
  expect_error(
    download_ecf(withr::local_tempdir(), month = "2026-9"),
    "YYYY-MM"
  )
  expect_length(server$listings, 0)
})

test_that("an explicit month cannot select tables of both sources", {
  server <- local_ecf_server(zipped = FALSE)
  dir <- withr::local_tempdir()
  tables <- c("cnaes", "regime_tributario")
  # Not even when the month is the latest of both.
  for (month in c("2026-09", "2026-12")) {
    expect_error(
      cnpj_download(month, tables = tables, dir = dir),
      "latest",
      info = month
    )
  }
  expect_length(server$listings, 0)
  expect_identical(nrow(server$downloads), 0L)
  expect_length(list.files(dir), 0)
})

test_that("\"latest\" downloads the tables of both sources", {
  server <- local_ecf_server()
  serve_month(server, "2026-08", "Cnaes.zip")
  serve_month(server, "2026-09")
  dir <- withr::local_tempdir()
  # The order of the tables does not matter.
  files <- suppressMessages(cnpj_download(
    tables = c("regime_tributario", "cnaes", "empresas"),
    dir = dir
  ))
  files <- files[order(files$file), ]
  expect_identical(
    files$file,
    c("Cnaes.zip", "Empresas0.zip", names(ecf_archives))
  )
  expect_identical(
    files$table,
    c("cnaes", "empresas", rep("regime_tributario", 3))
  )
  expect_identical(files$month, c(rep("2026-09", 2), rep("2026-12", 3)))
  expect_identical(
    files$path,
    c(
      file.path(dir, "2026-09", c("Cnaes.zip", "Empresas0.zip")),
      file.path(dir, "ecf", "2026-12", names(ecf_archives))
    )
  )
  expect_equal(file.size(files$path), files$size)
  expect_setequal(basename(server$downloads$url), files$file)

  expect_setequal(list.files(dir), c("2026-09", "ecf"))
  monthly <- utils::read.csv(file.path(dir, "2026-09", "files.csv"))
  expect_named(monthly, c("table", "file", "size"))
  expect_setequal(monthly$file, fixture_archives)
  snapshot <- utils::read.csv(file.path(dir, "ecf", "2026-12", "files.csv"))
  expect_true(all(names(ecf_archives) %in% snapshot$file))
  expect_false(any(fixture_archives %in% snapshot$file))
})

test_that("a replaced ECF file downloads from the start", {
  archive <- "entidades-lucro-presumido.zip"
  for (size in c(larger = 350, smaller = 40, same = 200)) {
    # The old version is complete, or stopped halfway.
    for (kept in c(200, 90)) {
      info <- paste(size, "new bytes,", kept, "old bytes")
      server <- local_ecf_server(zipped = FALSE)
      dir <- withr::local_tempdir()
      download_ecf(dir)
      path <- file.path(dir, "ecf", "2026-12", archive)
      writeBin(file_bytes(path)[seq_len(kept)], path)
      server$downloads <- server$downloads[0, ]

      replacement <- rep(as.raw(0xff), size)
      serve_ecf(server, archive, replacement, "2026-12-05 07:00:00")
      download_ecf(dir)
      expect_identical(server$downloads$file, archive, info = info)
      expect_identical(server$downloads$offset, 0, info = info)
      expect_identical(file_bytes(path), replacement, info = info)
      listing <- utils::read.csv(file.path(dir, "ecf", "2026-12", "files.csv"))
      expect_equal(listing$size[listing$file == archive], size, info = info)

      # The new version is now the known one.
      download_ecf(dir)
      expect_identical(nrow(server$downloads), 1L, info = info)
    }
  }
})

test_that("a ZIP without a recorded modified time downloads from the start", {
  archive <- "entidades-lucro-presumido.zip"
  # Each function leaves files.csv without the time of the local ZIPs.
  forget <- list(
    "no column" = function(path) {
      listing <- utils::read.csv(path)
      listing$modified <- NULL
      utils::write.csv(listing, path, row.names = FALSE)
    },
    "empty time" = function(path) {
      listing <- utils::read.csv(path)
      listing$modified <- NA
      utils::write.csv(listing, path, row.names = FALSE)
    },
    "invalid time" = function(path) {
      listing <- utils::read.csv(path)
      listing$modified <- "yesterday"
      utils::write.csv(listing, path, row.names = FALSE)
    },
    "no file" = unlink
  )
  for (case in names(forget)) {
    # The old version is complete, or stopped halfway.
    for (kept in c(200, 90)) {
      info <- paste0(case, ", ", kept, " old bytes")
      server <- local_ecf_server(zipped = FALSE)
      dir <- withr::local_tempdir()
      download_ecf(dir)
      snapshot_dir <- file.path(dir, "ecf", "2026-12")
      path <- file.path(snapshot_dir, archive)
      writeBin(file_bytes(path)[seq_len(kept)], path)
      forget[[case]](file.path(snapshot_dir, "files.csv"))
      server$downloads <- server$downloads[0, ]

      replacement <- rep(as.raw(0xff), 200)
      serve_ecf(server, archive, replacement, "2026-12-05 07:00:00")
      download_ecf(dir)
      # The other two ZIPs have no recorded time either.
      expect_setequal(server$downloads$file, names(ecf_archives))
      expect_identical(server$downloads$offset, c(0, 0, 0), info = info)
      expect_identical(file_bytes(path), replacement, info = info)

      # The times are now recorded, so nothing downloads again.
      download_ecf(dir)
      expect_identical(nrow(server$downloads), 3L, info = info)
    }
  }
})

test_that("monthly ZIPs resume even when files.csv has no modified time", {
  server <- local_source_server()
  serve_month(server, "2026-09", c("Cnaes.zip", "Empresas0.zip"))
  dir <- withr::local_tempdir()
  download <- function() {
    return(suppressMessages(
      cnpj_download("2026-09", tables = c("cnaes", "empresas"), dir = dir)
    ))
  }
  download()
  month_dir <- file.path(dir, "2026-09")
  path <- file.path(month_dir, "Empresas0.zip")
  bytes <- file_bytes(path)
  for (listed in c(TRUE, FALSE)) {
    writeBin(bytes[1:100], path)
    if (!listed) {
      unlink(file.path(month_dir, "files.csv"))
    }
    server$downloads <- server$downloads[0, ]
    download()
    expect_identical(server$downloads$file, "Empresas0.zip")
    expect_equal(server$downloads$offset, 100)
    expect_identical(file_bytes(path), bytes)
    # Monthly ZIPs keep the time of the source.
    expect_equal(
      file.mtime(path),
      as.POSIXct("2026-09-15 09:00:00", tz = "UTC"),
      ignore_attr = TRUE
    )
  }
})

test_that("an interrupted replacement resumes the new version", {
  server <- local_ecf_server(zipped = FALSE)
  dir <- withr::local_tempdir()
  download_ecf(dir)
  archive <- "entidades-lucro-real.zip"
  replacement <- rep(as.raw(0xff), 400)
  serve_ecf(server, archive, replacement, "2026-12-05 07:00:00")
  server$cut <- stats::setNames(150, archive)
  server$downloads <- server$downloads[0, ]
  expect_error(download_ecf(dir, max_tries = 1), archive, fixed = TRUE)
  path <- file.path(dir, "ecf", "2026-12", archive)
  expect_identical(file_bytes(path), replacement[1:150])

  server$cut <- numeric()
  download_ecf(dir)
  expect_identical(server$downloads$file, rep(archive, 2))
  expect_equal(server$downloads$offset, c(0, 150))
  expect_identical(file_bytes(path), replacement)
})

test_that("unchanged ECF files are skipped when complete and resume otherwise", {
  server <- local_ecf_server(zipped = FALSE)
  dir <- withr::local_tempdir()
  download_ecf(dir)
  server$downloads <- server$downloads[0, ]
  download_ecf(dir)
  expect_identical(nrow(server$downloads), 0L)

  archive <- "entidades-lucro-real.zip"
  path <- file.path(dir, "ecf", "2026-12", archive)
  bytes <- file_bytes(path)
  writeBin(bytes[1:120], path)
  download_ecf(dir)
  expect_identical(server$downloads$file, archive)
  expect_equal(server$downloads$offset, 120)
  expect_identical(file_bytes(path), bytes)
})

test_that("a newer ECF file starts a new snapshot and keeps the old one", {
  server <- local_ecf_server(zipped = FALSE)
  dir <- withr::local_tempdir()
  download_ecf(dir)
  old <- list.files(file.path(dir, "ecf", "2026-12"), full.names = TRUE)
  checksums <- tools::md5sum(old)
  server$downloads <- server$downloads[0, ]

  serve_ecf(
    server,
    "entidades-lucro-real.zip",
    rep(as.raw(0xff), 10),
    "2027-03-02 07:00:00"
  )
  files <- download_ecf(dir)
  expect_identical(unique(files$month), "2027-03")
  expect_identical(nrow(server$downloads), 3L)
  expect_equal(server$downloads$offset, c(0, 0, 0))
  expect_identical(tools::md5sum(old), checksums)
})
