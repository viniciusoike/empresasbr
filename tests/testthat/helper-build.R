# In the order of the test listing. Simples.zip is not last, as in the source,
# so that listing order differs from the order of the source configuration.
fixture_archives <- c(
  empresas = "Empresas0.zip",
  estabelecimentos = "Estabelecimentos0.zip",
  simples = "Simples.zip",
  socios = "Socios0.zip",
  cnaes = "Cnaes.zip",
  motivos = "Motivos.zip",
  municipios = "Municipios.zip",
  naturezas = "Naturezas.zip",
  paises = "Paises.zip",
  qualificacoes = "Qualificacoes.zip"
)

# Builds a download directory for one month from the CSV fixtures: one ZIP per
# table plus the files.csv listing that cnpj_download() writes. The listing also
# has a file outside the package's tables, which is not downloaded. With
# `legacy_listing = TRUE`, that file is Simples.zip, as in the months
# downloaded with version 0.1.0.
local_month_dir <- function(
  month = "2026-09",
  extra = character(),
  legacy_listing = FALSE,
  env = parent.frame()
) {
  testthat::skip_if_not(nzchar(Sys.which("zip")), "zip is not installed")
  testthat::skip_if_not(nzchar(Sys.which("unzip")), "unzip is not installed")
  dir <- withr::local_tempdir(.local_envir = env)
  month_dir <- file.path(dir, month)
  dir.create(month_dir)
  archives <- c(fixture_archives, extra)
  unmapped <- "Outros.zip"
  if (legacy_listing) {
    archives <- archives[names(archives) != "simples"]
    unmapped <- "Simples.zip"
  }
  tables <- names(archives)
  for (i in seq_along(archives)) {
    if (tables[[i]] == "simples") {
      file.copy(local_simples_zip(), file.path(month_dir, archives[[i]]))
      next
    }
    csv <- file.path(tempdir(), paste0("K3241.", toupper(tables[[i]])))
    file.copy(
      test_path("fixtures", paste0(tables[[i]], ".csv")),
      csv,
      overwrite = TRUE
    )
    utils::zip(file.path(month_dir, archives[[i]]), csv, flags = "-jq0")
    unlink(csv)
  }
  listing <- data.frame(
    table = c(tables, NA),
    file = c(unname(archives), unmapped),
    size = c(file.size(file.path(month_dir, archives)), 100)
  )
  utils::write.csv(
    listing,
    file.path(month_dir, "files.csv"),
    row.names = FALSE
  )
  return(dir)
}

# Builds Simples.zip from the CSV fixture, with an inner file name like the
# source's. The bytes are rewritten with LF line endings, as in the source,
# because a Windows checkout may convert the fixture to CRLF.
local_simples_zip <- function(env = parent.frame()) {
  testthat::skip_if_not(nzchar(Sys.which("zip")), "zip is not installed")
  testthat::skip_if_not(nzchar(Sys.which("unzip")), "unzip is not installed")
  dir <- withr::local_tempdir(.local_envir = env)
  rows <- readLines(test_path("fixtures", "simples.csv"))
  csv <- file.path(dir, "F.K03200$W.SIMPLES.CSV.D61114")
  writeBin(charToRaw(paste0(rows, "\n", collapse = "")), csv)
  zip <- file.path(dir, "Simples.zip")
  utils::zip(zip, csv, flags = "-jq0")
  return(zip)
}

hide_dir <- function(dir) {
  normalized <- gsub("\\", "/", dir, fixed = TRUE)
  return(function(x) {
    x <- gsub(dir, "<dir>", x, fixed = TRUE)
    return(gsub(normalized, "<dir>", x, fixed = TRUE))
  })
}

replace_month_archive <- function(dir, archive, text) {
  month_dir <- file.path(dir, "2026-09")
  csv <- file.path(withr::local_tempdir(), "fixture.csv")
  writeBin(charToRaw(text), csv)
  zip <- file.path(month_dir, archive)
  unlink(zip)
  utils::zip(zip, csv, flags = "-jq0")
  path <- file.path(month_dir, "files.csv")
  listing <- utils::read.csv(path)
  listing$size[listing$file == archive] <- file.size(zip)
  utils::write.csv(listing, path, row.names = FALSE)
  return(invisible(zip))
}

all_tables <- names(empresasbr_source$sources$cnpj$file_patterns)

# Interrupted builds ---------------------------------------------------------

# Overwrites a ZIP with zeros and keeps its size, so that a build fails when it
# reaches the file. Returns a function that repairs the ZIP.
break_archive <- function(zip) {
  bytes <- file_bytes(zip)
  writeBin(raw(length(bytes)), zip)
  return(function() writeBin(bytes, zip))
}

# Runs a build that must stop at a broken ZIP.
fail_build <- function(...) {
  return(invisible(testthat::expect_error(
    record_build(...),
    "integrity check"
  )))
}

# A directory with a month in which the build of `tables` stopped at `archive`,
# the last file of the listing.
local_incomplete_month <- function(
  archive = c(empresas = "Empresas1.zip"),
  tables = c("empresas", "cnaes"),
  env = parent.frame()
) {
  dir <- local_month_dir(extra = archive, env = env)
  break_archive(file.path(dir, "2026-09", archive))
  fail_build("2026-09", tables = tables, dir = dir)
  return(dir)
}

# Leaves only the `parquet` folder of a month or snapshot.
drop_sources <- function(period_dir) {
  zips <- list.files(period_dir, pattern = "[.]zip$", full.names = TRUE)
  return(unlink(c(zips, file.path(period_dir, "files.csv"))))
}

saved_manifest <- function(dir, period = "2026-09") {
  return(utils::read.csv(file.path(dir, period, "parquet", "manifest.csv")))
}

# The source file and `table_complete` of each manifest row, as one string.
completeness <- function(manifest) {
  return(paste(manifest$source_file, manifest$table_complete))
}

# Records the completeness of the manifest on disk after each write, which is
# what a build killed at that point leaves. Returns a function that gives the
# distinct states so far.
record_manifests <- function(dir, env = parent.frame()) {
  path <- file.path(dir, "2026-09", "parquet", "manifest.csv")
  states <- list()
  rename <- base::file.rename
  testthat::local_mocked_bindings(
    file.rename = function(from, to) {
      renamed <- rename(from, to)
      if (identical(to, path)) {
        states[[length(states) + 1L]] <<- completeness(saved_manifest(dir))
      }
      return(renamed)
    },
    .package = "base",
    .env = env
  )
  return(function() unique(states))
}

# Removes a column from a manifest, as in the builds made before it existed.
drop_manifest_column <- function(parquet_dir, column) {
  path <- file.path(parquet_dir, "manifest.csv")
  manifest <- utils::read.csv(path, colClasses = "character")
  manifest[[column]] <- NULL
  utils::write.csv(manifest, path, row.names = FALSE)
  return(invisible(path))
}

# The cnpj_build() calls that an error message suggests.
hinted_builds <- function(err) {
  text <- conditionMessage(err)
  return(regmatches(text, gregexpr("cnpj_build\\([^`\n]+\\)", text))[[1]])
}

# Expects `code` to stop because the build of `table` did not finish. The error
# for a local build gives the call that finishes it. A user cannot finish a
# published build, so that error gives no call.
expect_incomplete <- function(code, table, month, published = FALSE) {
  err <- tryCatch(code, error = identity)
  testthat::expect_s3_class(err, "error")
  if (!inherits(err, "error")) {
    return(invisible(err))
  }
  message <- conditionMessage(err)
  testthat::expect_match(message, table, fixed = TRUE)
  testthat::expect_match(message, month, fixed = TRUE)
  hints <- hinted_builds(err)
  if (published) {
    testthat::expect_match(message, "publish", ignore.case = TRUE)
    testthat::expect_match(message, "complete", ignore.case = TRUE)
    testthat::expect_length(hints, 0)
    return(invisible(err))
  }
  testthat::expect_length(hints, 1)
  for (hint in hints) {
    call <- match.call(cnpj_build, str2lang(hint))
    testthat::expect_identical(call$month, month)
    testthat::expect_identical(eval(call$tables), table)
  }
  return(invisible(err))
}

# Simultaneous builds --------------------------------------------------------

# Tries to lock a month or snapshot from a second R process, as another build
# would, and waits for the result. `locked` tells whether the process got the
# lock. If it did, it keeps the lock until `kill()` or the end of the test.
lock_elsewhere <- function(period_dir, env = parent.frame()) {
  parquet_dir <- file.path(period_dir, "parquet")
  dir.create(parquet_dir, showWarnings = FALSE)
  lock_path <- file.path(parquet_dir, ".lock")
  work_dir <- withr::local_tempdir(.local_envir = env)
  script <- file.path(work_dir, "lock.R")
  result <- file.path(work_dir, "result")
  # The process also ends by itself, after the test directory is deleted or
  # after two minutes, so that no failure leaves it running.
  writeLines(
    c(
      "args <- commandArgs(trailingOnly = TRUE)",
      "lock <- filelock::lock(args[[1]], timeout = 0)",
      "partial <- paste0(args[[2]], '.partial')",
      "writeLines(paste(c(!is.null(lock), Sys.getpid())), partial)",
      "file.rename(partial, args[[2]])",
      "end <- Sys.time() + 120",
      "while (!is.null(lock) && file.exists(args[[2]]) && Sys.time() < end) {",
      "  Sys.sleep(0.1)",
      "}"
    ),
    script
  )
  # R CMD check sets R_TESTS, which stops other R processes from starting.
  withr::local_envvar(
    R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep),
    R_TESTS = ""
  )
  system2(
    file.path(R.home("bin"), "Rscript"),
    c("--vanilla", shQuote(c(script, lock_path, result))),
    stdout = FALSE,
    stderr = FALSE,
    wait = FALSE
  )
  deadline <- Sys.time() + 30
  while (!file.exists(result)) {
    if (Sys.time() > deadline) {
      stop("The second R process did not start.")
    }
    Sys.sleep(0.02)
  }
  state <- as.integer(readLines(result))
  running <- state[[1]] == 1L
  locked <- running
  kill <- function() {
    if (running) {
      running <<- FALSE
      tools::pskill(state[[2]])
      # The system releases the lock when the process ends.
      lock <- filelock::lock(lock_path, timeout = 30000)
      if (is.null(lock)) {
        stop("The second R process did not end.")
      }
      filelock::unlock(lock)
    }
    return(invisible(NULL))
  }
  withr::defer(kill(), envir = env)
  return(list(locked = locked, kill = kill))
}

# Whether another process could start a build of the period now.
is_free <- function(period_dir) {
  other <- lock_elsewhere(period_dir)
  other$kill()
  return(other$locked)
}

# The files and folders in the Parquet directory, with their sizes and times. It
# leaves out the lock file.
parquet_state <- function(parquet_dir) {
  files <- list.files(
    parquet_dir,
    all.files = TRUE,
    recursive = TRUE,
    include.dirs = TRUE
  )
  files <- setdiff(files, ".lock")
  info <- file.info(file.path(parquet_dir, files))
  return(data.frame(file = files, size = info$size, modified = info$mtime))
}

# Leaves the files of two killed builds in `.tmp`, and next to them the files
# that later builds keep: a previous Parquet file and the folder of a build by
# an older version, which may hold one. Returns the paths of both groups.
leave_tmp_files <- function(parquet_dir) {
  tmp_root <- file.path(parquet_dir, ".tmp")
  deleted <- file.path(
    tmp_root,
    c(
      "build-1a2b/file5e6f.csv",
      "build-1a2b/file7a8b.parquet",
      "build-1a2b/duckdb/duckdb_temp_storage-0.tmp",
      "build-3c4d/file9c0d.csv"
    )
  )
  kept <- file.path(
    tmp_root,
    c("file1a2b/file3c4d.parquet", "previous-1a2b.parquet")
  )
  for (path in c(deleted, kept)) {
    dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
    writeLines(basename(path), path)
  }
  return(list(deleted = deleted, kept = kept))
}
