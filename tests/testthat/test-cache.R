# Fixtures -------------------------------------------------------------------

# Writes a file of `size` bytes and the folders above it.
write_bytes <- function(path, size = 10) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  writeBin(raw(size), path)
  return(invisible(path))
}

period_path <- function(dir, month, source = "cnpj") {
  if (source == "cnpj") {
    return(file.path(dir, month))
  }
  return(file.path(dir, source, month))
}

# The names of the files that the package writes in a month or snapshot, with
# the Parquet files of the first two ZIPs. Only the manifest needs contents.
period_files <- function(source = "cnpj") {
  if (source == "cnpj") {
    zips <- c("Empresas0.zip", "Cnaes.zip")
    parquet <- c("empresas/empresas0.parquet", "cnaes/cnaes.parquet")
  } else {
    zips <- c("entidades-lucro-real.zip", "entidades-imunes-e-isentas.zip")
    parquet <- c(
      "regime_tributario/entidades-lucro-real.parquet",
      "imunes_isentas/entidades-imunes-e-isentas.parquet"
    )
  }
  return(c(
    zips,
    "files.csv",
    file.path("parquet", c("manifest.csv", parquet))
  ))
}

# Writes a manifest that records files of 10 bytes, the default of
# write_bytes(), so that cnpj_build() would skip them. It has no CRC-32, because
# these ZIPs hold nothing.
write_manifest <- function(path, zips, parquet) {
  utils::write.csv(
    data.frame(
      month = basename(path),
      table = dirname(parquet),
      source_file = zips,
      source_bytes = 10,
      parquet_file = parquet,
      parquet_bytes = 10,
      duplicate_rows = 0,
      blank_rows = 0,
      md5 = unname(tools::md5sum(file.path(path, "parquet", parquet)))
    ),
    file.path(path, "parquet", "manifest.csv"),
    row.names = FALSE
  )
  return(invisible(path))
}

# Adds a month or snapshot to `dir` and returns its folder. Real builds are
# slower, so only the tests that need one use the build helpers.
add_period <- function(dir, month, source = "cnpj") {
  path <- period_path(dir, month, source)
  files <- period_files(source)
  for (file in files) {
    write_bytes(file.path(path, file))
  }
  # A build writes the Parquet files after the download.
  Sys.setFileTime(file.path(path, files[1:2]), Sys.time() - 60)
  write_manifest(path, files[1:2], sub("^parquet/", "", files[5:6]))
  write_bytes(file.path(path, "parquet", ".lock"), 0)
  return(path)
}

# A directory with the month and the snapshot 2026-12, both downloaded and
# built.
local_built_cache <- function(env = parent.frame()) {
  dir <- local_month_dir("2026-12", env = env)
  record_build("2026-12", tables = c("empresas", "cnaes"), dir = dir)
  local_ecf_server()
  download_ecf(dir)
  build_ecf(dir)
  return(dir)
}

# Every file and folder under `dir`, with the size of the files.
cache_state <- function(dir) {
  files <- list.files(
    dir,
    all.files = TRUE,
    recursive = TRUE,
    include.dirs = TRUE,
    no.. = TRUE
  )
  paths <- file.path(dir, files)
  size <- ifelse(dir.exists(paths), NA, file.size(paths))
  return(data.frame(file = files, size = size))
}

total_size <- function(dir) {
  return(sum(cache_state(dir)$size, na.rm = TRUE))
}

# Links `link` to `target`, or skips the test. On Windows, folders get a
# junction, which needs no permission. Deleting it first keeps the cleanup of the
# test away from its target.
link_to <- function(target, link, env = parent.frame()) {
  if (.Platform$OS.type == "windows" && dir.exists(target)) {
    linked <- Sys.junction(target, link)
    withr::defer(unlink(link, recursive = TRUE), envir = env)
  } else {
    linked <- suppressWarnings(file.symlink(target, link)) &&
      nzchar(Sys.readlink(link))
  }
  skip_if_not(linked, "the platform cannot create the link")
  return(invisible(link))
}

leads_to <- function(link, target) {
  return(identical(normalizePath(link), normalizePath(target)))
}

# Moves a file or folder out of the cache and leaves a link in its place.
# Returns the new path.
move_and_link <- function(path, env = parent.frame()) {
  target <- file.path(withr::local_tempdir(.local_envir = env), basename(path))
  if (!file.rename(path, target)) {
    stop("Could not move the fixture.")
  }
  link_to(target, path, env = env)
  return(target)
}

# The message of the error in `code`, on one line. A test that expects an error
# also checks this text, so that an unrelated error does not count.
error_text <- function(code) {
  err <- tryCatch(suppressMessages(code), error = identity)
  expect_s3_class(err, "error")
  if (!inherits(err, "error")) {
    return("")
  }
  return(gsub("[[:space:]]+", " ", conditionMessage(err)))
}

clear_quietly <- function(...) {
  return(suppressMessages(cnpj_cache_clear(...)))
}

# What print() shows, in the output or in messages, and what it returns.
record_print <- function(x) {
  withr::local_options(width = 1000, cli.width = 1000)
  output <- utils::capture.output(
    recorded <- record_conditions(withVisible(print(x)))
  )
  return(list(
    text = paste(c(output, recorded$messages), collapse = "\n"),
    value = recorded$value$value,
    visible = recorded$value$visible
  ))
}

cache_columns <- c("source", "month", "zip_bytes", "parquet_bytes", "path")

# cnpj_cache() ---------------------------------------------------------------

test_that("cnpj_cache() gives the sizes of a built month and snapshot", {
  dir <- local_built_cache()
  periods <- c(period_path(dir, "2026-12"), period_path(dir, "2026-12", "ecf"))

  cache <- cnpj_cache(dir)

  expect_s3_class(cache, c("cnpj_cache", "data.frame"), exact = TRUE)
  expect_named(cache, cache_columns)
  expect_identical(cache$source, c("cnpj", "ecf"))
  expect_identical(cache$month, c("2026-12", "2026-12"))
  expect_equal(
    cache$zip_bytes,
    vapply(
      periods,
      \(path) sum(file.size(list.files(path, "[.]zip$", full.names = TRUE))),
      numeric(1),
      USE.NAMES = FALSE
    )
  )
  expect_equal(
    cache$parquet_bytes,
    c(
      sum(saved_manifest(dir, "2026-12")$parquet_bytes),
      sum(saved_manifest(dir, "ecf/2026-12")$parquet_bytes)
    )
  )
  expect_identical(normalizePath(cache$path), normalizePath(periods))
})

test_that("cnpj_cache() lists months and then snapshots, in date order", {
  dir <- withr::local_tempdir()
  add_period(dir, "2026-12", "ecf")
  add_period(dir, "2026-10")
  add_period(dir, "2025-12")
  add_period(dir, "2026-01", "ecf")
  add_period(dir, "2026-09")

  cache <- cnpj_cache(dir)

  expect_identical(cache$source, rep(c("cnpj", "ecf"), c(3, 2)))
  expect_identical(
    cache$month,
    c("2025-12", "2026-09", "2026-10", "2026-01", "2026-12")
  )
})

test_that("cnpj_cache() gives zero bytes for what a month does not have", {
  dir <- withr::local_tempdir()
  write_bytes(file.path(dir, "2026-09", "Cnaes.zip"), 25)
  write_bytes(file.path(dir, "2026-10", "parquet", "cnaes", "cnaes.parquet"), 7)

  cache <- cnpj_cache(dir)

  expect_equal(cache$zip_bytes, c(25, 0))
  expect_equal(cache$parquet_bytes, c(0, 7))
})

test_that("cnpj_cache() leaves out folders that are not months", {
  dir <- withr::local_tempdir()
  add_period(dir, "2026-11")
  add_period(dir, "2026-11-old")
  add_period(dir, "backup", "ecf")

  cache <- cnpj_cache(dir)

  expect_identical(cache$source, "cnpj")
  expect_identical(cache$month, "2026-11")
})

test_that("cnpj_cache() gives zero rows for an empty or missing directory", {
  empty <- withr::local_tempdir()
  missing <- file.path(empty, "missing")

  for (dir in c(empty, missing)) {
    cache <- cnpj_cache(dir)
    expect_s3_class(cache, c("cnpj_cache", "data.frame"), exact = TRUE)
    expect_named(cache, cache_columns)
    expect_identical(nrow(cache), 0L)
  }
  expect_identical(
    list.files(empty, all.files = TRUE, no.. = TRUE),
    character()
  )
})

test_that("cnpj_cache() prints the directory and readable sizes", {
  dir <- withr::local_tempdir()
  write_bytes(file.path(dir, "2026-09", "Empresas0.zip"), 2500000)
  write_bytes(
    file.path(dir, "2026-09", "parquet", "empresas", "empresas0.parquet"),
    1200
  )
  cache <- cnpj_cache(dir)

  printed <- record_print(cache)

  expect_match(printed$text, basename(dir), fixed = TRUE)
  expect_match(printed$text, "2026-09", fixed = TRUE)
  expect_match(printed$text, cnpj_format_bytes(2500000), fixed = TRUE)
  expect_match(printed$text, cnpj_format_bytes(1200), fixed = TRUE)
  expect_false(printed$visible)
  expect_identical(printed$value, cache)
})

test_that("an empty cache prints its directory", {
  dir <- withr::local_tempdir()
  cache <- cnpj_cache(dir)

  printed <- record_print(cache)

  expect_match(printed$text, basename(dir), fixed = TRUE)
  expect_false(printed$visible)
  expect_identical(printed$value, cache)
})

test_that("both functions use the cache directory by default", {
  dir <- withr::local_tempdir()
  withr::local_options(empresasbr.cache_dir = dir)
  month_dir <- add_period(dir, "2026-09")

  expect_identical(cnpj_cache()$month, "2026-09")
  clear_quietly("2026-09")
  expect_false(dir.exists(month_dir))
})

test_that("both functions check `dir`", {
  expect_match(error_text(cnpj_cache(dir = 1)), "directory path")
  expect_match(error_text(cnpj_cache_clear("all", dir = 1)), "directory path")
  # An empty path would lead to the root of the disk.
  expect_match(error_text(cnpj_cache(dir = "")), "directory path")
  expect_match(error_text(cnpj_cache_clear("all", dir = "")), "directory path")
})

# Selection ------------------------------------------------------------------

test_that("cnpj_cache_clear() needs a month and explains the options", {
  dir <- withr::local_tempdir()
  add_period(dir, "2026-09")
  before <- cache_state(dir)

  message <- error_text(cnpj_cache_clear(dir = dir))

  expect_match(message, "month", fixed = TRUE)
  expect_match(message, "YYYY-MM", fixed = TRUE)
  expect_match(message, "\"all\"", fixed = TRUE)
  expect_identical(cache_state(dir), before)
})

test_that("cnpj_cache_clear() accepts only one label or \"all\"", {
  dir <- withr::local_tempdir()
  add_period(dir, "2026-09")
  add_period(dir, "2026-10")
  before <- cache_state(dir)

  invalid <- list(
    "latest",
    "2026-9",
    "2026",
    "",
    "../2026-09",
    "2026-*",
    NA_character_,
    NULL,
    202609,
    character(),
    c("2026-09", "2026-10")
  )
  for (month in invalid) {
    message <- error_text(cnpj_cache_clear(month, dir = dir))
    expect_match(message, "YYYY-MM", fixed = TRUE, info = deparse(month))
  }
  expect_identical(cache_state(dir), before)
})

test_that("cnpj_cache_clear() checks `what` and `source`", {
  dir <- withr::local_tempdir()
  add_period(dir, "2026-09")
  before <- cache_state(dir)

  expect_match(
    error_text(cnpj_cache_clear("2026-09", what = "parquet", dir = dir)),
    "zip"
  )
  for (source in list("cnjp", c("cnpj", "other"), NA_character_, 1)) {
    message <- error_text(
      cnpj_cache_clear("2026-09", source = source, dir = dir)
    )
    expect_match(message, "ecf", info = deparse(source))
  }
  expect_identical(cache_state(dir), before)
})

test_that("a label selects the month and `source` can select the snapshot", {
  cases <- list(
    list(source = NULL, deleted = "cnpj"),
    list(source = "cnpj", deleted = "cnpj"),
    list(source = "ecf", deleted = "ecf"),
    list(source = c("cnpj", "ecf"), deleted = c("cnpj", "ecf"))
  )
  for (case in cases) {
    dir <- withr::local_tempdir()
    paths <- c(
      cnpj = add_period(dir, "2026-12"),
      ecf = add_period(dir, "2026-12", "ecf")
    )
    others <- c(
      add_period(dir, "2026-11"),
      add_period(dir, "2026-11", "ecf")
    )
    kept <- c(paths[setdiff(names(paths), case$deleted)], others)
    before <- lapply(kept, cache_state)

    clear_quietly("2026-12", source = case$source, dir = dir)

    info <- deparse(case$source)
    expect_false(any(dir.exists(paths[case$deleted])), info = info)
    expect_identical(lapply(kept, cache_state), before, info = info)
  }
})

test_that("\"all\" selects both sources unless `source` names one", {
  cases <- list(
    list(source = NULL, deleted = c("cnpj", "ecf")),
    list(source = "cnpj", deleted = "cnpj"),
    list(source = "ecf", deleted = "ecf")
  )
  for (case in cases) {
    dir <- withr::local_tempdir()
    paths <- list(
      cnpj = c(add_period(dir, "2026-11"), add_period(dir, "2026-12")),
      ecf = c(
        add_period(dir, "2026-01", "ecf"),
        add_period(dir, "2026-12", "ecf")
      )
    )
    kept <- unlist(paths[setdiff(names(paths), case$deleted)])
    before <- lapply(kept, cache_state)

    clear_quietly("all", source = case$source, dir = dir)

    info <- deparse(case$source)
    expect_false(any(dir.exists(unlist(paths[case$deleted]))), info = info)
    expect_identical(lapply(kept, cache_state), before, info = info)
  }
})

test_that("a label that exists only as a snapshot stops with advice", {
  dir <- withr::local_tempdir()
  add_period(dir, "2026-11")
  add_period(dir, "2026-12", "ecf")
  before <- cache_state(dir)

  message <- error_text(cnpj_cache_clear("2026-12", dir = dir))

  expect_match(message, "2026-12", fixed = TRUE)
  expect_match(message, "source = \"ecf\"", fixed = TRUE)
  expect_identical(cache_state(dir), before)
})

# Deletion -------------------------------------------------------------------

test_that("clearing a built month deletes everything the package wrote", {
  dir <- local_built_cache()
  month_dir <- period_path(dir, "2026-12")
  snapshot_dir <- period_path(dir, "2026-12", "ecf")
  size <- total_size(month_dir)
  snapshot <- cache_state(snapshot_dir)

  result <- record_conditions(
    withVisible(cnpj_cache_clear("2026-12", dir = dir))
  )

  expect_false(dir.exists(month_dir))
  expect_identical(cache_state(snapshot_dir), snapshot)
  expect_equal(result$value$value, size)
  expect_false(result$value$visible)
  expect_match(paste(result$messages, collapse = " "), "2026-12", fixed = TRUE)

  size <- total_size(snapshot_dir)
  expect_equal(clear_quietly("2026-12", source = "ecf", dir = dir), size)
  expect_false(dir.exists(snapshot_dir))
  # The root belongs to the user.
  expect_true(dir.exists(dir))
})

test_that("clearing the ZIPs keeps the listing and the queries", {
  dir <- local_built_cache()
  # The month also has ZIPs of tables that are not built.
  zips <- c(
    file.path("2026-12", saved_manifest(dir, "2026-12")$source_file),
    file.path("ecf/2026-12", saved_manifest(dir, "ecf/2026-12")$source_file)
  )
  size <- sum(file.size(file.path(dir, zips)))
  before <- cache_state(dir)
  cnaes <- collect_table("cnaes", month = "2026-12", dir = dir)
  regimes <- collect_table("regime_tributario", month = "2026-12", dir = dir)

  freed <- clear_quietly("all", what = "zip", dir = dir)

  expect_equal(freed, size)
  after <- before[!before$file %in% zips, ]
  rownames(after) <- NULL
  expect_identical(cache_state(dir), after)
  expect_identical(
    collect_table("cnaes", month = "2026-12", dir = dir),
    cnaes
  )
  expect_identical(
    collect_table("regime_tributario", month = "2026-12", dir = dir),
    regimes
  )
})

test_that("a month without a build is cleared only with what = \"all\"", {
  for (what in c("zip", "all")) {
    dir <- withr::local_tempdir()
    month_dir <- file.path(dir, "2026-09")
    # The second file is an interrupted download.
    write_bytes(file.path(month_dir, "Empresas0.zip"), 30)
    write_bytes(file.path(month_dir, "Socios3.zip"), 5)
    write_bytes(file.path(month_dir, "files.csv"), 12)

    before <- cache_state(dir)

    freed <- clear_quietly("2026-09", what = what, dir = dir)

    if (what == "zip") {
      # These ZIPs can be the only copy.
      expect_equal(freed, 0)
      expect_identical(cache_state(dir), before)
    } else {
      expect_equal(freed, 47)
      expect_false(dir.exists(month_dir))
    }
  }
})

test_that("clearing a month deletes what a killed build left", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  parquet_dir <- file.path(month_dir, "parquet")
  write_bytes(file.path(parquet_dir, "manifest.csv.partial"))
  write_bytes(file.path(parquet_dir, ".tmp", "build-1a2b", "file5e6f.csv"))
  write_bytes(
    file.path(parquet_dir, ".tmp", "build-1a2b", "duckdb", "storage-0.tmp")
  )
  size <- total_size(month_dir)

  freed <- clear_quietly("2026-09", dir = dir)

  expect_equal(freed, size)
  expect_false(dir.exists(month_dir))
})

test_that("cnpj_cache_clear() says when there is nothing to delete", {
  dir <- withr::local_tempdir()
  add_period(dir, "2026-09")
  clear_quietly("2026-09", what = "zip", dir = dir)
  before <- cache_state(dir)
  missing <- file.path(dir, "missing")

  calls <- list(
    list("2026-09", what = "zip", dir = dir),
    list("2026-10", dir = dir),
    list("all", source = "ecf", dir = dir),
    list("all", dir = missing)
  )
  for (args in calls) {
    result <- record_conditions(withVisible(do.call(cnpj_cache_clear, args)))
    info <- deparse1(args)
    expect_equal(result$value$value, 0, info = info)
    expect_false(result$value$visible, info = info)
    message <- paste(result$messages, collapse = " ")
    expect_match(message, "nothing", ignore.case = TRUE, info = info)
    expect_match(message, "cnpj_cache()", fixed = TRUE, info = info)
    period <- if (args[[1]] == "all") "snapshot" else paste("month", args[[1]])
    expect_match(message, period, fixed = TRUE, info = info)
  }
  expect_identical(cache_state(dir), before)
})

test_that("what = \"zip\" keeps the ZIPs that are not built, and says so", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  snapshot_dir <- add_period(dir, "2026-12", "ecf")
  # Not in the manifest.
  write_bytes(file.path(month_dir, "Socios0.zip"))
  # In the manifest, without the Parquet file.
  unlink(file.path(month_dir, "parquet", "cnaes", "cnaes.parquet"))
  # Replaced after the build.
  write_bytes(file.path(snapshot_dir, "entidades-lucro-real.zip"), 25)

  result <- record_conditions(cnpj_cache_clear("all", what = "zip", dir = dir))

  expect_equal(result$value, 20)
  expect_identical(
    list.files(dir, "[.]zip$", recursive = TRUE),
    c(
      "2026-09/Cnaes.zip",
      "2026-09/Socios0.zip",
      "ecf/2026-12/entidades-lucro-real.zip"
    )
  )
  message <- grep("Kept", result$messages, value = TRUE)
  expect_match(message, "Cnaes.zip.*Socios0.zip.*entidades-lucro-real.zip")
  expect_match(message, "cnpj_build()", fixed = TRUE)

  clear_quietly("all", dir = dir)
  expect_identical(cache_state(dir)$file, character())
})

test_that("what = \"zip\" keeps the ZIPs of a table whose build stopped", {
  dir <- local_month_dir(extra = c(empresas = "Empresas1.zip"))
  month_dir <- file.path(dir, "2026-09")
  repair <- break_archive(file.path(month_dir, "Empresas1.zip"))
  fail_build("2026-09", tables = c("empresas", "cnaes"), dir = dir)

  result <- record_conditions(
    cnpj_cache_clear("2026-09", what = "zip", dir = dir)
  )

  expect_false(file.exists(file.path(month_dir, "Cnaes.zip")))
  message <- grep("Kept", result$messages, value = TRUE)
  expect_match(message, "still needs.*Empresas0.zip.*Empresas1.zip")

  # The build can finish, and then the ZIPs can go.
  repair()
  built <- record_build("2026-09", tables = "empresas", dir = dir)
  expect_true(all(built$manifest$table_complete))
  clear_quietly("2026-09", what = "zip", dir = dir)
  expect_identical(list.files(month_dir, "^Empresas"), character())
  expect_gt(nrow(collect_table("empresas", month = "2026-09", dir = dir)), 0)
})

test_that("what = \"zip\" keeps a ZIP replaced by one of the same size", {
  dir <- local_month_dir()
  zip <- replace_month_archive(dir, "Cnaes.zip", "0000001;Activity A\n")
  size <- file.size(zip)
  record_build("2026-09", tables = "cnaes", dir = dir)
  replace_month_archive(dir, "Cnaes.zip", "0000001;Activity B\n")
  expect_identical(file.size(zip), size)

  expect_equal(clear_quietly("2026-09", what = "zip", dir = dir), 0)

  expect_true(file.exists(zip))
  built <- record_build("2026-09", tables = "cnaes", dir = dir)
  expect_match(paste(built$messages, collapse = " "), "Converting")
  expect_equal(clear_quietly("2026-09", what = "zip", dir = dir), size)
})

test_that("what = \"zip\" keeps all ZIPs of a table with a newer one", {
  dir <- local_built_cache()
  snapshot_dir <- period_path(dir, "2026-12", "ecf")
  zips <- list.files(snapshot_dir, "lucro.*[.]zip$", full.names = TRUE)
  expect_length(zips, 3)
  # A download of another version of the same size. The build needs the other
  # ZIPs of the table to convert it.
  Sys.setFileTime(zips[[1]], Sys.time() + 60)

  freed <- clear_quietly("2026-12", what = "zip", source = "ecf", dir = dir)

  expect_equal(freed, 0)
  expect_identical(file.exists(zips), c(TRUE, TRUE, TRUE))
})

test_that("what = \"zip\" keeps the ZIP of a damaged Parquet file", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  parquet <- file.path(month_dir, "parquet", "cnaes", "cnaes.parquet")
  writeBin(as.raw(1:10), parquet)

  clear_quietly("2026-09", what = "zip", dir = dir)

  expect_identical(list.files(month_dir, "[.]zip$"), "Cnaes.zip")
})

test_that("tables of manifests without `table_complete` count as complete", {
  dir <- local_month_dir()
  record_build("2026-09", tables = "cnaes", dir = dir)
  month_dir <- file.path(dir, "2026-09")
  drop_manifest_column(file.path(month_dir, "parquet"), "table_complete")

  clear_quietly("2026-09", what = "zip", dir = dir)

  expect_false(file.exists(file.path(month_dir, "Cnaes.zip")))
})

test_that("a failed deletion keeps the ZIPs, the listing and the manifest", {
  dir <- withr::local_tempdir()
  first <- add_period(dir, "2026-09")
  second <- add_period(dir, "2026-10")
  held <- file.path(second, "parquet", "empresas", "empresas0.parquet")
  # On Windows, an open query holds the file.
  delete <- base::unlink
  message <- local({
    local_mocked_bindings(
      unlink = function(x, ...) delete(setdiff(x, held), ...),
      .package = "base"
    )
    error_text(cnpj_cache_clear("all", dir = dir))
  })

  expect_match(message, "Could not delete.*2026-10.*empresas0.parquet")
  expect_match(message, "dbDisconnect")
  expect_match(message, "Already deleted.*2026-09/Cnaes.zip")
  expect_false(dir.exists(first))
  kept <- file.path(
    second,
    c("Empresas0.zip", "files.csv", "parquet/manifest.csv")
  )
  expect_identical(kept[!file.exists(kept)], character())

  clear_quietly("all", dir = dir)
  expect_false(dir.exists(second))
})

test_that("a call with nothing to delete writes nothing", {
  dir <- withr::local_tempdir()
  write_bytes(file.path(dir, "2026-09", "parquet", "notes.txt"))
  write_bytes(file.path(dir, "2026-10", "Cnaes.zip"))
  dir.create(file.path(dir, "2026-10", "parquet"))
  before <- cache_state(dir)

  expect_equal(clear_quietly("2026-09", dir = dir), 0)
  expect_equal(clear_quietly("all", what = "zip", dir = dir), 0)

  expect_identical(cache_state(dir), before)
})

test_that("cnpj_cache_clear() says when other files stay in the folder", {
  dir <- withr::local_tempdir()
  add_period(dir, "2026-09")
  write_bytes(file.path(add_period(dir, "2026-10"), "notes.csv"))

  result <- record_conditions(cnpj_cache_clear("all", dir = dir))

  message <- grep("Other files", result$messages, value = TRUE)
  expect_match(message, "2026-10")
  expect_no_match(message, "2026-09")
  # There is nothing to say when the ZIPs are the only files to delete.
  add_period(dir, "2026-09")
  result <- record_conditions(cnpj_cache_clear("all", what = "zip", dir = dir))
  expect_no_match(paste(result$messages, collapse = " "), "Other files")
})

# Lock -----------------------------------------------------------------------

test_that("cnpj_cache_clear() deletes nothing while one build is running", {
  dir <- withr::local_tempdir()
  first <- add_period(dir, "2026-09")
  second <- add_period(dir, "2026-10")
  snapshot <- add_period(dir, "2026-12", "ecf")
  before <- cache_state(dir)

  for (locked in c(second, snapshot)) {
    # A second process holds the lock, because filelock gives a process that
    # has a lock the same lock again.
    other <- lock_elsewhere(locked)
    expect_true(other$locked)
    for (what in c("all", "zip")) {
      message <- error_text(cnpj_cache_clear("all", what = what, dir = dir))
      expect_match(message, "build", info = paste(locked, what))
      expect_identical(cache_state(dir), before, info = paste(locked, what))
    }
    # The locks of the other folders are released.
    expect_true(is_free(first))
    other$kill()
  }

  clear_quietly("all", dir = dir)
  expect_false(any(dir.exists(c(first, second, snapshot))))
})

test_that("a month can be cleared after a build was refused", {
  dir <- local_month_dir()
  month_dir <- file.path(dir, "2026-09")
  record_build("2026-09", tables = "cnaes", dir = dir)
  other <- lock_elsewhere(month_dir)
  expect_true(other$locked)
  message <- error_text(cnpj_build("2026-09", tables = "cnaes", dir = dir))
  expect_match(message, "another build")
  other$kill()

  clear_quietly("2026-09", dir = dir)

  expect_false(dir.exists(month_dir))
})

test_that("a build of another month does not stop cnpj_cache_clear()", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  other <- lock_elsewhere(add_period(dir, "2026-10"))
  expect_true(other$locked)

  clear_quietly("2026-09", dir = dir)

  expect_false(dir.exists(month_dir))
})

test_that("clearing the ZIPs releases the lock", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")

  clear_quietly("2026-09", what = "zip", dir = dir)

  expect_false(file.exists(file.path(month_dir, "Empresas0.zip")))
  expect_true(is_free(month_dir))
})

# Valid files that look wrong ------------------------------------------------

test_that("the user's files inside a month stay", {
  user_files <- c(
    "notes.csv",
    ".notes",
    "Outros.zip",
    "Empresas0.zip.bak",
    "Empresas0 (1).zip",
    "backup/Empresas0.zip",
    # A folder with the name of an archive.
    "Socios0.zip/notes.txt",
    "parquet/notes.txt",
    "parquet/x.parquet",
    "parquet/manifest-old.csv",
    "parquet/backup/x.parquet",
    "parquet/empresas/notes.txt",
    "parquet/empresas/old/x.parquet",
    "parquet/empresas/old.parquet/x.parquet",
    "parquet/.tmp/notes.txt"
  )
  for (what in c("all", "zip")) {
    dir <- withr::local_tempdir()
    month_dir <- add_period(dir, "2026-09")
    for (file in user_files) {
      write_bytes(file.path(month_dir, file))
    }

    clear_quietly("2026-09", what = what, dir = dir)

    kept <- file.exists(file.path(month_dir, user_files))
    expect_identical(user_files[!kept], character(), info = what)
    expect_false(file.exists(file.path(month_dir, "Empresas0.zip")))
    own <- file.exists(file.path(month_dir, "parquet", "manifest.csv"))
    expect_identical(own, what == "zip")
  }
})

test_that("files named as in the other source stay", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-12")
  snapshot_dir <- add_period(dir, "2026-12", "ecf")
  kept <- c(
    file.path(month_dir, "entidades-lucro-real.zip"),
    file.path(month_dir, "parquet", "regime_tributario", "x.parquet"),
    file.path(snapshot_dir, "Empresas0.zip"),
    file.path(snapshot_dir, "parquet", "empresas", "x.parquet")
  )
  for (path in kept) {
    write_bytes(path)
  }

  clear_quietly("all", dir = dir)

  expect_identical(kept[!file.exists(kept)], character())
  expect_false(file.exists(file.path(month_dir, "Empresas0.zip")))
  expect_false(
    file.exists(file.path(snapshot_dir, "entidades-lucro-real.zip"))
  )
})

test_that("previous versions that a build could not restore stay", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  left <- leave_tmp_files(file.path(month_dir, "parquet"))

  clear_quietly("2026-09", dir = dir)

  expect_false(any(file.exists(left$deleted)))
  expect_identical(left$kept[!file.exists(left$kept)], character())
})

test_that("folders that are not months or snapshots stay", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-11")
  snapshot_dir <- add_period(dir, "2026-12", "ecf")
  kept <- c(
    add_period(dir, "2026-11-old"),
    add_period(dir, "backup"),
    add_period(dir, "2026-12-old", "ecf"),
    add_period(dir, "backup", "ecf")
  )
  # A file with the name of a month.
  file <- write_bytes(file.path(dir, "2026-10"))
  before <- lapply(kept, cache_state)

  clear_quietly("2026-11", dir = dir)
  expect_false(dir.exists(month_dir))
  expect_identical(lapply(kept, cache_state), before)

  clear_quietly("all", dir = dir)
  expect_false(dir.exists(snapshot_dir))
  expect_identical(lapply(kept, cache_state), before)
  expect_true(file.exists(file))
})

test_that("a linked file loses only the link", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  links <- file.path(
    month_dir,
    c("Empresas0.zip", "parquet/empresas/empresas0.parquet")
  )
  targets <- vapply(links, move_and_link, character(1), env = environment())

  clear_quietly("2026-09", what = "zip", dir = dir)
  # The deleted link gives NA.
  expect_identical(
    nzchar(Sys.readlink(links), keepNA = TRUE) %in% TRUE,
    c(FALSE, TRUE)
  )
  expect_equal(unname(file.size(targets)), c(10, 10))

  clear_quietly("2026-09", dir = dir)
  expect_false(dir.exists(month_dir))
  expect_equal(unname(file.size(targets)), c(10, 10))
})

test_that("a linked folder stops the call before anything is deleted", {
  for (folder in c("", "parquet", "parquet/empresas")) {
    dir <- withr::local_tempdir()
    first <- add_period(dir, "2026-09")
    second <- add_period(dir, "2026-10")
    link <- if (nzchar(folder)) file.path(second, folder) else second
    target <- move_and_link(link)
    before <- cache_state(first)
    linked <- cache_state(target)

    for (what in c("all", "zip")) {
      info <- paste(folder, what)
      message <- error_text(cnpj_cache_clear("all", what = what, dir = dir))
      expect_match(message, "link", info = info)
      expect_identical(cache_state(first), before, info = info)
      expect_identical(cache_state(target), linked, info = info)
      expect_true(leads_to(link, target), info = info)
      expect_true(file.exists(file.path(second, "Empresas0.zip")), info = info)
    }
  }
})

test_that("the targets of links in the temporary folder stay", {
  outside <- withr::local_tempdir()
  target <- write_bytes(file.path(outside, "build-9z9z", "data.csv"))

  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  killed <- file.path(month_dir, "parquet", ".tmp", "build-1a2b")
  dir.create(killed, recursive = TRUE)
  link_to(outside, file.path(killed, "link"))
  link_to(outside, file.path(month_dir, "parquet", ".tmp", "build-3c4d"))
  clear_quietly("2026-09", dir = dir)
  expect_false(dir.exists(killed))
  expect_true(file.exists(target))

  # The spec does not say whether a linked `.tmp` stops the call.
  month_dir <- add_period(dir, "2026-10")
  link_to(outside, file.path(month_dir, "parquet", ".tmp"))
  err <- tryCatch(clear_quietly("2026-10", dir = dir), error = identity)
  if (inherits(err, "error")) {
    expect_match(conditionMessage(err), "link")
  }
  expect_true(file.exists(target))
})

test_that("files in a folder that matches the path as a pattern stay", {
  names <- c("cache[12]" = "cache1")
  if (.Platform$OS.type != "windows") {
    names <- c(names, "cache*" = "cache-other", "cache?" = "cacheX")
  }
  for (name in names(names)) {
    root <- withr::local_tempdir()
    dir <- file.path(root, name)
    sibling <- file.path(root, names[[name]])
    for (path in c(dir, sibling)) {
      month_dir <- add_period(path, "2026-09")
      write_bytes(
        file.path(month_dir, "parquet", ".tmp", "build-1a2b", "data.csv")
      )
    }
    before <- cache_state(sibling)

    clear_quietly("2026-09", what = "zip", dir = dir)
    expect_false(file.exists(file.path(dir, "2026-09", "Empresas0.zip")))
    expect_identical(cache_state(sibling), before, info = name)

    clear_quietly("2026-09", dir = dir)
    expect_false(dir.exists(file.path(dir, "2026-09")), info = name)
    expect_identical(cache_state(sibling), before, info = name)
  }
})

test_that("a linked snapshot folder stops the call that selects snapshots", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  add_period(dir, "2026-12", "ecf")
  target <- move_and_link(file.path(dir, "ecf"))
  before <- cache_state(month_dir)
  linked <- cache_state(target)

  calls <- list(
    list("all", dir = dir),
    list("all", what = "zip", dir = dir),
    list("2026-12", source = "ecf", dir = dir)
  )
  for (args in calls) {
    info <- deparse1(args)
    expect_match(error_text(do.call(cnpj_cache_clear, args)), "link")
    expect_identical(cache_state(month_dir), before, info = info)
    expect_identical(cache_state(target), linked, info = info)
  }

  # The months do not depend on the link.
  clear_quietly("all", source = "cnpj", dir = dir)
  expect_false(dir.exists(month_dir))
  expect_identical(cache_state(target), linked)
})

test_that("only Parquet files named after a source ZIP are deleted", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  parquet_dir <- file.path(month_dir, "parquet")
  recorded <- file.path(parquet_dir, "empresas", "empresas-extra.parquet")
  outside <- file.path(month_dir, "x.parquet")
  user_files <- file.path(
    parquet_dir,
    c(
      "empresas/x.parquet",
      "empresas/empresas0-copy.parquet",
      "empresas/cnaes.parquet",
      "cnaes/cnaes1.parquet"
    )
  )
  for (path in c(recorded, outside, user_files)) {
    write_bytes(path)
  }
  # The second row leads out of the folder of its table.
  utils::write.csv(
    data.frame(
      table = "empresas",
      parquet_file = c(
        "empresas/empresas-extra.parquet",
        "empresas/../../x.parquet"
      )
    ),
    file.path(parquet_dir, "manifest.csv"),
    row.names = FALSE
  )

  clear_quietly("2026-09", dir = dir)

  kept <- c(outside, user_files)
  expect_identical(kept[!file.exists(kept)], character())
  expect_false(file.exists(recorded))
  expect_false(
    file.exists(file.path(parquet_dir, "empresas", "empresas0.parquet"))
  )
})

test_that("the sizes count only what cnpj_cache_clear() deletes", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  before <- cnpj_cache(dir)
  write_bytes(file.path(month_dir, "Outros.zip"), 100)
  write_bytes(file.path(month_dir, "parquet", "empresas", "x.parquet"), 100)

  expect_equal(before$zip_bytes, 20)
  expect_equal(before$parquet_bytes, 20)
  expect_identical(cnpj_cache(dir), before)
  expect_equal(clear_quietly("2026-09", what = "zip", dir = dir), 20)
  expect_equal(cnpj_cache(dir)$zip_bytes, 0)
})

test_that("cnpj_cache_clear() says when it keeps a previous version", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  leave_tmp_files(file.path(month_dir, "parquet"))

  result <- record_conditions(cnpj_cache_clear("2026-09", dir = dir))

  messages <- paste(result$messages, collapse = " ")
  expect_match(messages, "Kept .*previous-1a2b[.]parquet")
})

test_that("a path with a tilde is cleared", {
  skip_on_os("windows")
  home <- withr::local_tempdir()
  withr::local_envvar(HOME = home)
  skip_if_not(path.expand("~") == home, "R does not read HOME again")
  month_dir <- add_period(file.path(home, "cache"), "2026-09")

  expect_gt(clear_quietly("2026-09", dir = "~/cache"), 0)

  expect_false(dir.exists(month_dir))
})

test_that("links are found where Sys.readlink() does not work", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  target <- move_and_link(file.path(month_dir, "parquet"))
  before <- cache_state(target)
  # As on Windows.
  local_mocked_bindings(
    Sys.readlink = function(paths) rep("", length(paths)),
    .package = "base"
  )

  expect_match(error_text(cnpj_cache_clear("all", dir = dir)), "link")

  expect_identical(cache_state(target), before)
  expect_true(file.exists(file.path(month_dir, "Empresas0.zip")))
})

test_that("cnpj_cache() does not open the ZIPs", {
  dir <- local_built_cache()
  local_mocked_bindings(
    cnpj_zip_crc32 = function(path) stop("The ZIP was opened.")
  )

  expect_identical(nrow(cnpj_cache(dir)), 2L)
})

test_that("cnpj_cache() counts what killed builds left", {
  dir <- withr::local_tempdir()
  month_dir <- add_period(dir, "2026-09")
  write_bytes(
    file.path(month_dir, "parquet", ".tmp", "build-1a2b", "duckdb", "x.tmp"),
    300
  )

  expect_equal(cnpj_cache(dir)$parquet_bytes, 320)
})

test_that("cnpj_cache() counts zero for linked folders", {
  sizes <- list(
    "ecf" = c(0, 0),
    "ecf/2026-12" = c(0, 0),
    "ecf/2026-12/parquet" = c(20, 0),
    "ecf/2026-12/parquet/imunes_isentas" = c(20, 10)
  )
  for (folder in names(sizes)) {
    dir <- withr::local_tempdir()
    add_period(dir, "2026-12", "ecf")
    move_and_link(file.path(dir, folder))

    cache <- cnpj_cache(dir)

    expect_identical(cache$month, "2026-12", info = folder)
    expect_equal(
      c(cache$zip_bytes, cache$parquet_bytes),
      sizes[[folder]],
      info = folder
    )
  }
})

test_that("cnpj_cache() leaves out months without files of the package", {
  dir <- withr::local_tempdir()
  write_bytes(file.path(dir, "2026-09", "notes.csv"))
  dir.create(file.path(dir, "2026-10"))
  write_bytes(file.path(dir, "2026-11", "files.csv"))

  expect_identical(cnpj_cache(dir)$month, "2026-11")
})
