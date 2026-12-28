read_parquet <- function(path) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  return(DBI::dbGetQuery(
    con,
    paste("SELECT * FROM read_parquet(", DBI::dbQuoteString(con, path), ")")
  ))
}

test_that("cnpj_build() converts every table and writes a manifest", {
  dir <- local_month_dir()
  manifest <- suppressMessages(cnpj_build(
    "2026-09",
    tables = all_tables,
    dir = dir
  ))
  parquet_dir <- file.path(dir, "2026-09", "parquet")

  expect_named(
    manifest,
    c(
      "month",
      "table",
      "source_file",
      "source_bytes",
      "source_crc32",
      "parquet_file",
      "parquet_bytes",
      "rows",
      "invalid_dates",
      "nul_bytes",
      "duplicate_rows",
      "blank_rows",
      "padded_codes",
      "table_complete",
      "md5"
    )
  )
  expect_equal(manifest$duplicate_rows, rep(0, 10))
  expect_equal(manifest$blank_rows, rep(0, 10))
  expect_equal(manifest$padded_codes, rep(0, 10))
  expect_identical(manifest$table_complete, rep(TRUE, 10))
  expect_identical(manifest$table, names(fixture_archives))
  expect_identical(
    manifest$parquet_file,
    file.path(
      names(fixture_archives),
      paste0(tolower(sub("[.]zip$", "", fixture_archives)), ".parquet")
    )
  )
  paths <- file.path(parquet_dir, manifest$parquet_file)
  expect_true(all(file.exists(paths)))
  expect_equal(
    manifest$rows,
    ifelse(names(fixture_archives) == "simples", 8, 1)
  )
  expect_equal(manifest$parquet_bytes, unname(file.size(paths)))
  expect_identical(manifest$md5, unname(tools::md5sum(paths)))
  expect_equal(
    manifest$invalid_dates,
    as.numeric(names(fixture_archives) == "estabelecimentos")
  )

  saved <- utils::read.csv(
    file.path(parquet_dir, "manifest.csv"),
    colClasses = "character"
  )
  expect_identical(saved$md5, manifest$md5)

  empresas <- read_parquet(paths[[1]])
  expect_identical(empresas$cnpj_basico, "00012345")
  expect_identical(empresas$razao_social, 'Razão "Árvore"')

  # Only the ZIPs, the listing and the Parquet directory remain.
  expect_setequal(
    list.files(file.path(dir, "2026-09")),
    c(unname(fixture_archives), "files.csv", "parquet")
  )
  expect_setequal(
    setdiff(
      list.files(parquet_dir, all.files = TRUE, no.. = TRUE),
      ".lock"
    ),
    c(names(fixture_archives), "manifest.csv")
  )
})

test_that("cnpj_build() converts Simples from its ZIP", {
  dir <- local_month_dir()
  manifest <- suppressMessages(
    cnpj_build("2026-09", tables = "simples", dir = dir)
  )
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  path <- file.path(parquet_dir, "simples", "simples.parquet")
  expect_true(file.exists(path))
  expect_identical(
    manifest,
    data.frame(
      month = "2026-09",
      table = "simples",
      source_file = "Simples.zip",
      source_bytes = file.size(file.path(dir, "2026-09", "Simples.zip")),
      # The CRC-32 of simples.csv, computed with zlib.
      source_crc32 = "8ea456f7",
      parquet_file = "simples/simples.parquet",
      parquet_bytes = file.size(path),
      rows = 8,
      invalid_dates = 0,
      nul_bytes = 0,
      duplicate_rows = 0,
      blank_rows = 0,
      padded_codes = 0,
      table_complete = TRUE,
      md5 = unname(tools::md5sum(path))
    )
  )
  expect_equal(cnpj_read_manifest(parquet_dir), manifest)
  expect_identical(nrow(read_parquet(path)), 8L)
})

test_that("Simples does not change the manifest rows of the other tables", {
  others <- setdiff(names(fixture_archives), "simples")
  dir <- local_month_dir()
  all <- suppressMessages(cnpj_build("2026-09", tables = all_tables, dir = dir))
  legacy_dir <- local_month_dir(legacy_listing = TRUE)
  legacy <- suppressMessages(
    cnpj_build("2026-09", tables = others, dir = legacy_dir)
  )
  expect_identical(legacy$table, others)
  expect_setequal(all$table, c(others, "simples"))
  without_simples <- all[all$table != "simples", ]
  rownames(without_simples) <- NULL
  expect_equal(without_simples, legacy)
})

test_that("adding Simples to a built month keeps the other tables", {
  others <- setdiff(names(fixture_archives), "simples")
  dir <- local_month_dir()
  original <- suppressMessages(
    cnpj_build("2026-09", tables = others, dir = dir)
  )
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  paths <- file.path(parquet_dir, original$parquet_file)
  modified <- file.mtime(paths)
  converted <- character()
  convert <- cnpj_convert_csv
  local_mocked_bindings(cnpj_convert_csv = function(csv, output, table, ...) {
    converted <<- c(converted, table)
    return(convert(csv, output, table, ...))
  })

  manifest <- suppressMessages(
    cnpj_build("2026-09", tables = "simples", dir = dir)
  )
  expect_identical(manifest$table, "simples")
  expect_identical(converted, "simples")
  saved <- cnpj_read_manifest(parquet_dir)
  expect_identical(saved$table, names(fixture_archives))
  kept <- saved[saved$table != "simples", ]
  rownames(kept) <- NULL
  expect_equal(kept, original)
  expect_identical(unname(tools::md5sum(paths)), original$md5)
  expect_identical(file.mtime(paths), modified)
})

test_that("cnpj_build() reports rows and validation results", {
  dir <- local_month_dir()
  expect_snapshot(
    invisible(cnpj_build("2026-09", tables = all_tables, dir = dir)),
    transform = hide_dir(dir)
  )
})

test_that("cnpj_build() skips built files unless overwrite is TRUE", {
  dir <- local_month_dir()
  original <- suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir)
  )
  path <- file.path(dir, "2026-09", "parquet", "cnaes", "cnaes.parquet")
  conversions <- 0L
  convert <- cnpj_convert_csv
  local_mocked_bindings(cnpj_convert_csv = function(...) {
    conversions <<- conversions + 1L
    return(convert(...))
  })
  manifest <- suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir)
  )
  expect_identical(manifest, original)
  expect_identical(conversions, 0L)

  manifest <- suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir, overwrite = TRUE)
  )
  expect_identical(read_parquet(path)$codigo, "0000001")
  expect_identical(manifest$md5, unname(tools::md5sum(path)))
  expect_identical(conversions, 1L)
})

test_that("resuming rebuilds missing, truncated and same-size corrupt Parquet", {
  dir <- local_month_dir()
  original <- suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir)
  )
  path <- file.path(dir, "2026-09", "parquet", original$parquet_file)
  bytes <- readBin(path, "raw", file.size(path))
  for (damage in c("missing", "truncated", "same-size")) {
    switch(
      damage,
      missing = unlink(path),
      truncated = writeBin(bytes[1:10], path),
      `same-size` = writeBin(c(as.raw(0), bytes[-1]), path)
    )
    manifest <- suppressMessages(
      cnpj_build("2026-09", tables = "cnaes", dir = dir)
    )
    expect_identical(unname(tools::md5sum(path)), original$md5, info = damage)
    expect_identical(manifest$md5, original$md5, info = damage)
  }
})

test_that("resuming rebuilds outputs when the source listing changes", {
  dir <- local_month_dir()
  original <- suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir)
  )
  replace_month_archive(dir, "Cnaes.zip", '"0000001";"Updated activity"\n')
  manifest <- suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir)
  )
  path <- file.path(dir, "2026-09", "parquet", manifest$parquet_file)
  expect_identical(read_parquet(path)$descricao, "Updated activity")
  expect_equal(
    manifest$source_bytes,
    unname(file.size(file.path(dir, "2026-09", "Cnaes.zip")))
  )
  expect_identical(manifest$md5, unname(tools::md5sum(path)))
  expect_false(identical(manifest$md5, original$md5))
})

test_that("a failed overwrite preserves the published Parquet and manifest", {
  dir <- local_month_dir()
  original <- suppressMessages(
    cnpj_build("2026-09", tables = "motivos", dir = dir)
  )
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  path <- file.path(parquet_dir, original$parquet_file)
  manifest_path <- file.path(parquet_dir, "manifest.csv")
  saved <- readBin(manifest_path, "raw", file.size(manifest_path))
  zip <- file.path(dir, "2026-09", "Motivos.zip")
  bytes <- readBin(zip, "raw", file.size(zip))
  offset <- grepRaw("Motivo", bytes, fixed = TRUE)
  bytes[offset] <- charToRaw("X")
  writeBin(bytes, zip)

  archive_error <- tryCatch(
    suppressMessages(
      cnpj_build("2026-09", tables = "motivos", dir = dir, overwrite = TRUE)
    ),
    error = identity
  )
  expect_s3_class(archive_error, "error")
  expect_identical(unname(tools::md5sum(path)), original$md5)
  expect_identical(readBin(manifest_path, "raw", length(saved)), saved)

  replace_month_archive(dir, "Motivos.zip", '"01";"Motivo";"extra column"\n')
  conversion_error <- tryCatch(
    suppressMessages(
      cnpj_build("2026-09", tables = "motivos", dir = dir, overwrite = TRUE)
    ),
    error = identity
  )
  expect_s3_class(conversion_error, "error")
  expect_identical(unname(tools::md5sum(path)), original$md5)
  expect_identical(readBin(manifest_path, "raw", length(saved)), saved)
  expect_false(dir.exists(file.path(parquet_dir, ".tmp")))
})

test_that("failed Parquet publication preserves the published files", {
  dir <- local_month_dir()
  original <- suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir)
  )
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  path <- file.path(parquet_dir, original$parquet_file)
  manifest_path <- file.path(parquet_dir, "manifest.csv")
  saved <- unname(tools::md5sum(manifest_path))
  rename <- base::file.rename
  local_mocked_bindings(
    file.rename = function(from, to) {
      if (identical(to, path)) {
        return(FALSE)
      }
      return(rename(from, to))
    },
    .package = "base"
  )
  err <- tryCatch(
    suppressMessages(
      cnpj_build("2026-09", tables = "cnaes", dir = dir, overwrite = TRUE)
    ),
    error = identity
  )
  expect_s3_class(err, "error")
  expect_match(conditionMessage(err), "Could not publish the Parquet file")
  expect_identical(unname(tools::md5sum(path)), original$md5)
  expect_identical(unname(tools::md5sum(manifest_path)), saved)
  expect_false(dir.exists(file.path(parquet_dir, ".tmp")))
})

test_that("manifest publication failures stop the build and keep the old manifest", {
  dir <- local_month_dir()
  suppressMessages(cnpj_build("2026-09", tables = "cnaes", dir = dir))
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  path <- file.path(parquet_dir, "manifest.csv")
  saved <- unname(tools::md5sum(path))
  rename <- base::file.rename
  local_mocked_bindings(
    file.rename = function(from, to) {
      if (identical(to, path)) {
        return(FALSE)
      }
      return(rename(from, to))
    },
    .package = "base"
  )
  err <- tryCatch(
    suppressMessages(cnpj_build("2026-09", tables = "motivos", dir = dir)),
    error = identity
  )
  expect_s3_class(err, "error")
  if (inherits(err, "error")) {
    expect_match(conditionMessage(err), "Could not publish the manifest")
    expect_match(conditionMessage(err), "manifest.csv", fixed = TRUE)
  }
  expect_identical(unname(tools::md5sum(path)), saved)
  expect_false(file.exists(paste0(path, ".partial")))
  expect_false(file.exists(file.path(
    parquet_dir,
    "motivos",
    "motivos.parquet"
  )))
})

test_that("a failed manifest publication preserves the previous build", {
  dir <- local_month_dir()
  original <- suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir)
  )
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  parquet_path <- file.path(parquet_dir, original$parquet_file)
  manifest_path <- file.path(parquet_dir, "manifest.csv")
  original_data <- read_parquet(parquet_path)
  replace_month_archive(dir, "Cnaes.zip", "0000001;Updated activity\n")

  rename <- base::file.rename
  local_mocked_bindings(
    file.rename = function(from, to) {
      if (identical(to, manifest_path)) {
        return(FALSE)
      }
      return(rename(from, to))
    },
    .package = "base"
  )
  expect_error(
    suppressMessages(cnpj_build(
      "2026-09",
      tables = "cnaes",
      dir = dir,
      overwrite = TRUE
    )),
    "Could not publish the manifest"
  )

  saved_manifest <- utils::read.csv(manifest_path)
  expect_identical(unname(tools::md5sum(parquet_path)), saved_manifest$md5)
  expect_equal(read_parquet(parquet_path), original_data)

  query <- cnpj_tbl("cnaes", month = "2026-09", dir = dir)
  on.exit(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  expect_equal(as.data.frame(dplyr::collect(query)), original_data)
  expect_false(dir.exists(file.path(parquet_dir, ".tmp")))
})

test_that("a failed retry preserves an earlier Parquet recovery backup", {
  dir <- local_month_dir()
  original <- suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir)
  )
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  parquet_path <- file.path(parquet_dir, original$parquet_file)
  manifest_path <- file.path(parquet_dir, "manifest.csv")
  manifest_bytes <- readBin(manifest_path, "raw", file.size(manifest_path))
  replace_month_archive(dir, "Cnaes.zip", '"0000001";"Updated activity"\n')

  fail_rollback <- function() {
    rename <- base::file.rename
    copy <- base::file.copy
    manifest_failed <- FALSE
    local_mocked_bindings(
      file.rename = function(from, to) {
        if (identical(to, manifest_path)) {
          manifest_failed <<- TRUE
          return(FALSE)
        }
        if (manifest_failed && identical(to, parquet_path)) {
          return(FALSE)
        }
        return(rename(from, to))
      },
      file.copy = function(from, to, ...) {
        if (manifest_failed && identical(to, parquet_path)) {
          return(FALSE)
        }
        return(copy(from, to, ...))
      },
      .package = "base"
    )
    return(tryCatch(
      suppressMessages(cnpj_build(
        "2026-09",
        tables = "cnaes",
        dir = dir,
        overwrite = TRUE
      )),
      error = identity
    ))
  }
  first_error <- fail_rollback()
  expect_s3_class(first_error, "error")
  expect_match(conditionMessage(first_error), "restore the previous Parquet")

  recovery_files <- list.files(
    file.path(parquet_dir, ".tmp"),
    pattern = "[.]parquet$",
    recursive = TRUE,
    full.names = TRUE
  )
  expect_length(recovery_files, 1L)
  expect_identical(unname(tools::md5sum(recovery_files)), original$md5)

  replace_month_archive(dir, "Cnaes.zip", '"0000001";"bad";"extra"\n')
  retry_error <- tryCatch(
    suppressMessages(cnpj_build(
      "2026-09",
      tables = "cnaes",
      dir = dir,
      overwrite = TRUE
    )),
    error = identity
  )
  expect_s3_class(retry_error, "error")
  expect_true(file.exists(recovery_files))
  expect_identical(unname(tools::md5sum(recovery_files)), original$md5)
  expect_identical(
    readBin(manifest_path, "raw", length(manifest_bytes)),
    manifest_bytes
  )
})

test_that("building more tables keeps earlier manifest rows", {
  dir <- local_month_dir()
  suppressMessages(cnpj_build("2026-09", tables = "cnaes", dir = dir))
  manifest <- suppressMessages(
    cnpj_build("2026-09", tables = "motivos", dir = dir)
  )
  expect_identical(manifest$table, "motivos")
  saved <- utils::read.csv(file.path(dir, "2026-09", "parquet", "manifest.csv"))
  expect_identical(saved$table, c("cnaes", "motivos"))
})

test_that("cnpj_build() removes manifest rows for source shards no longer listed", {
  dir <- local_month_dir(extra = c(cnaes = "Cnaes2.zip"))
  suppressWarnings(suppressMessages(cnpj_build(
    "2026-09",
    tables = c("cnaes", "motivos"),
    dir = dir
  )))
  month_dir <- file.path(dir, "2026-09")
  listing_path <- file.path(month_dir, "files.csv")
  listing <- utils::read.csv(listing_path)
  listing <- listing[listing$file != "Cnaes2.zip", , drop = FALSE]
  utils::write.csv(listing, listing_path, row.names = FALSE)

  manifest <- suppressWarnings(suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir)
  ))
  saved <- utils::read.csv(file.path(month_dir, "parquet", "manifest.csv"))
  query <- cnpj_tbl("cnaes", month = "2026-09", dir = dir)
  on.exit(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))

  expect_identical(manifest$source_file, "Cnaes.zip")
  expect_identical(saved$table, c("cnaes", "motivos"))
  expect_equal(nrow(dplyr::collect(query)), 1L)
})

test_that("Parquet files without a manifest row are rebuilt", {
  dir <- local_month_dir()
  path <- file.path(dir, "2026-09", "parquet", "cnaes", "cnaes.parquet")
  dir.create(dirname(path), recursive = TRUE)
  writeBin(charToRaw("orphan"), path)
  suppressMessages(cnpj_build("2026-09", tables = "cnaes", dir = dir))
  expect_identical(read_parquet(path)$codigo, "0000001")
})

test_that("cnpj_build() uses the latest downloaded month", {
  dir <- local_month_dir()
  dir.create(file.path(dir, "2026-10"))
  manifest <- suppressMessages(cnpj_build(tables = "cnaes", dir = dir))
  expect_identical(manifest$month, "2026-09")
})

test_that("cnpj_build() stops when downloads are missing or incomplete", {
  dir <- local_month_dir()
  expect_snapshot(
    error = TRUE,
    cnpj_build("2026-08", tables = all_tables, dir = dir),
    transform = hide_dir(dir)
  )
  unlink(file.path(dir, "2026-09", "Paises.zip"))
  con <- file(file.path(dir, "2026-09", "Cnaes.zip"), "ab")
  writeBin(raw(1), con)
  close(con)
  expect_snapshot(
    error = TRUE,
    cnpj_build("2026-09", tables = all_tables, dir = dir)
  )
  expect_false(dir.exists(file.path(dir, "2026-09", "parquet")))
})

test_that("cnpj_build() gives the download call for tables not in the listing", {
  dir <- local_month_dir(legacy_listing = TRUE)
  # cnaes is in the listing, so the call names only the missing table.
  err <- tryCatch(
    cnpj_build(tables = c("cnaes", "simples"), dir = dir),
    error = identity
  )
  expect_s3_class(err, "error")
  expect_match(
    conditionMessage(err),
    "The 2026-09 listing has no files for \"simples\"",
    fixed = TRUE
  )
  expect_match(
    conditionMessage(err),
    'cnpj_download(month = "2026-09", tables = "simples")',
    fixed = TRUE
  )
  expect_false(dir.exists(file.path(dir, "2026-09", "parquet")))

  path <- file.path(dir, "2026-09", "files.csv")
  listing <- utils::read.csv(path)
  utils::write.csv(
    listing[listing$file != "Cnaes.zip", ],
    path,
    row.names = FALSE
  )
  expect_error(
    cnpj_build("2026-09", tables = c("cnaes", "simples"), dir = dir),
    'cnpj_download(month = "2026-09", tables = c("cnaes", "simples"))',
    fixed = TRUE
  )
})

test_that("cnpj_build() validates its arguments", {
  dir <- local_month_dir()
  expect_snapshot(error = TRUE, cnpj_build(dir = dir))
  expect_snapshot(
    error = TRUE,
    cnpj_build("2026-9", tables = "cnaes", dir = dir)
  )
  expect_snapshot(error = TRUE, cnpj_build(tables = "clientes", dir = dir))
  empty <- withr::local_tempdir()
  expect_snapshot(
    error = TRUE,
    cnpj_build(tables = "cnaes", dir = empty),
    transform = hide_dir(empty)
  )
})

test_that("a corrupt archive stops the build without publishing it", {
  dir <- local_month_dir()
  path <- file.path(dir, "2026-09", "Motivos.zip")
  bytes <- readBin(path, "raw", file.size(path))
  offset <- grepRaw("Motivo", bytes, fixed = TRUE)
  bytes[offset + 0:5] <- charToRaw("Xotivo")
  writeBin(bytes, path)
  err <- tryCatch(
    suppressMessages(
      cnpj_build("2026-09", tables = c("motivos", "cnaes"), dir = dir)
    ),
    error = identity
  )
  expect_match(conditionMessage(err), "integrity check")
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  expect_false(
    file.exists(file.path(parquet_dir, "motivos", "motivos.parquet"))
  )
  expect_identical(
    utils::read.csv(file.path(parquet_dir, "manifest.csv"))$table,
    "cnaes"
  )
})

test_that("the integrity error says how to download the file again", {
  local_ecf_server()
  ecf_dir <- withr::local_tempdir()
  download_ecf(ecf_dir)
  cases <- list(
    motivos = file.path(local_month_dir(), "2026-09", "Motivos.zip"),
    regime_tributario = file.path(
      ecf_dir,
      "ecf",
      "2026-12",
      "entidades-lucro-real.zip"
    )
  )
  dirs <- c(
    motivos = dirname(dirname(cases$motivos)),
    regime_tributario = ecf_dir
  )
  contents <- c(motivos = "Motivo", regime_tributario = "LUCRO REAL")
  for (table in names(cases)) {
    path <- cases[[table]]
    bytes <- file_bytes(path)
    offset <- grepRaw(contents[[table]], bytes, fixed = TRUE)
    bytes[[offset]] <- charToRaw("X")
    writeBin(bytes, path)
    err <- tryCatch(
      record_build(tables = table, dir = dirs[[table]]),
      error = identity
    )
    expect_s3_class(err, "error")
    message <- conditionMessage(err)
    expect_match(message, "integrity check", info = table)
    expect_match(message, basename(path), fixed = TRUE, info = table)
    expect_match(message, "exit status [1-9]", info = table)
    expect_match(message, "bad CRC", fixed = TRUE, info = table)
    expect_match(message, "delete", ignore.case = TRUE, info = table)
    expect_match(message, "cnpj_download", fixed = TRUE, info = table)
    expect_identical(file_bytes(path), bytes, info = table)
  }
})

test_that("duplicate cnpj_basico values in empresas raise a warning", {
  dir <- local_month_dir(extra = c(empresas = "Empresas1.zip"))
  expect_warning(
    suppressMessages(cnpj_build("2026-09", tables = "empresas", dir = dir)),
    "1 duplicated"
  )
})

test_that("NUL bytes are removed from text and counted", {
  dir <- local_month_dir()
  path <- file.path(dir, "2026-09", "Cnaes.zip")
  csv <- file.path(withr::local_tempdir(), "K3241.CNAES")
  writeBin(
    c(charToRaw('"0000001";"Atividade'), as.raw(c(0, 0)), charToRaw('"\n')),
    csv
  )
  unlink(path)
  utils::zip(path, csv, flags = "-jq0")
  files_csv <- file.path(dir, "2026-09", "files.csv")
  listing <- utils::read.csv(files_csv)
  listing$size[listing$file == "Cnaes.zip"] <- file.size(path)
  utils::write.csv(listing, files_csv, row.names = FALSE)

  expect_snapshot(
    manifest <- cnpj_build("2026-09", tables = "cnaes", dir = dir),
    transform = hide_dir(dir)
  )
  expect_equal(manifest$nul_bytes, 2)
  parquet <- file.path(dir, "2026-09", "parquet", manifest$parquet_file)
  expect_identical(read_parquet(parquet)$descricao, "Atividade")
})

test_that("cnpj_build() keeps a CRLF in the first record of a CSV with LF endings", {
  dir <- local_month_dir()
  csv <- '"1";"A\r\nB"\n"2";"C"\n'
  replace_month_archive(dir, "Cnaes.zip", csv)
  manifest <- suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir)
  )
  expect_equal(manifest$rows, 2)
  expect_equal(manifest$duplicate_rows, 0)
  expect_equal(manifest$nul_bytes, 0)
  path <- file.path(dir, "2026-09", "parquet", manifest$parquet_file)
  cnaes <- read_parquet(path)
  cnaes <- cnaes[order(cnaes$codigo), ]
  expect_identical(cnaes$codigo, c("1", "2"))
  expect_identical(cnaes$descricao, c("A\r\nB", "C"))
})

test_that("exact duplicates and blank key duplicates are dropped and counted", {
  dir <- local_month_dir()
  replace_month_archive(
    dir,
    "Empresas0.zip",
    paste0(
      c(
        # Exact duplicate of a complete row.
        '"00000001";"ALFA";"2062";"49";"10,00";"01";""',
        '"00000001";"ALFA";"2062";"49";"10,00";"01";""',
        # Blank row that duplicates a complete row.
        '"00000002";"BETA";"2062";"49";"0,00";"05";""',
        '"00000002";"";"0000";"00";"0,00";"";""',
        # Two identical blank rows next to a complete row.
        '"00000003";"GAMA";"2062";"49";"5,00";"03";""',
        '"00000003";"";"0000";"00";"0,00";"";""',
        '"00000003";"";"0000";"00";"0,00";"";""',
        # A blank row without a complete row is kept.
        '"00000004";"";"0000";"00";"0,00";"";""',
        # Conflicting complete rows are kept.
        '"00000005";"DELTA";"2062";"49";"1,00";"01";""',
        '"00000005";"EPSILON";"2062";"49";"2,00";"01";""'
      ),
      collapse = "\n"
    )
  )
  expect_snapshot(
    manifest <- cnpj_build("2026-09", tables = "empresas", dir = dir),
    transform = hide_dir(dir)
  )
  expect_equal(manifest$rows, 6)
  expect_equal(manifest$duplicate_rows, 2)
  expect_equal(manifest$blank_rows, 2)
  path <- file.path(dir, "2026-09", "parquet", manifest$parquet_file)
  empresas <- read_parquet(path)
  empresas <- empresas[order(empresas$cnpj_basico, empresas$razao_social), ]
  expect_identical(
    empresas$cnpj_basico,
    c("00000001", "00000002", "00000003", "00000004", "00000005", "00000005")
  )
  expect_identical(
    empresas$razao_social,
    c("ALFA", "BETA", "GAMA", "", "DELTA", "EPSILON")
  )
})

test_that("exact duplicate rows in socios are dropped", {
  dir <- local_month_dir()
  dated <- '"00012345";"2";"Socio";"00000000191";"49";"20260115";"";"0";"";"";"4"'
  # An empty date becomes NULL, and NULL rows must still match each other.
  undated <- '"00012345";"2";"Outro";"00000000272";"49";"";"";"0";"";"";"4"'
  other <- '"00012345";"2";"Socio";"00000000191";"22";"20260115";"";"0";"";"";"4"'
  replace_month_archive(
    dir,
    "Socios0.zip",
    paste(dated, dated, undated, undated, undated, other, sep = "\n")
  )
  manifest <- suppressMessages(
    cnpj_build("2026-09", tables = "socios", dir = dir)
  )
  expect_equal(manifest$rows, 3)
  expect_equal(manifest$duplicate_rows, 3)
  expect_equal(manifest$blank_rows, 0)
  path <- file.path(dir, "2026-09", "parquet", manifest$parquet_file)
  socios <- read_parquet(path)
  expect_setequal(socios$nome_socio, c("Socio", "Outro", "Socio"))
  expect_setequal(socios$qualificacao_socio, c("49", "49", "22"))
})

test_that("deduplication compares raw rows before lossy cleaning", {
  dir <- local_month_dir()
  row <- function(date) {
    paste0(
      '"00012345";"2";"Socio";"00000000191";"49";"',
      date,
      '";"";"0";"";"";"4"'
    )
  }
  replace_month_archive(
    dir,
    "Socios0.zip",
    paste(row("20260230"), row("20260230"), row("20260231"), sep = "\n")
  )

  manifest <- suppressMessages(
    cnpj_build("2026-09", tables = "socios", dir = dir)
  )

  expect_equal(manifest$rows, 2)
  expect_equal(manifest$duplicate_rows, 1)
  expect_equal(manifest$invalid_dates, 3)
  path <- file.path(dir, "2026-09", "parquet", manifest$parquet_file)
  socios <- read_parquet(path)
  expect_equal(nrow(socios), 2)
  expect_true(all(is.na(socios$data_entrada_sociedade)))
})

test_that("manifests without duplicate counts are rebuilt", {
  dir <- local_month_dir()
  suppressMessages(cnpj_build("2026-09", tables = "cnaes", dir = dir))
  path <- file.path(dir, "2026-09", "parquet", "manifest.csv")
  saved <- utils::read.csv(path, colClasses = "character")
  saved$duplicate_rows <- NULL
  saved$blank_rows <- NULL
  utils::write.csv(saved, path, row.names = FALSE)
  messages <- character()
  manifest <- withCallingHandlers(
    cnpj_build("2026-09", tables = "cnaes", dir = dir),
    message = function(m) {
      messages <<- c(messages, conditionMessage(m))
      invokeRestart("muffleMessage")
    }
  )
  expect_false(any(grepl("Skipping", messages)))
  expect_equal(manifest$duplicate_rows, 0)
})

test_that("a month built before padded_codes existed is not converted again", {
  dir <- local_month_dir()
  tables <- c("empresas", "cnaes")
  original <- record_build("2026-09", tables = tables, dir = dir)$manifest
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  paths <- file.path(parquet_dir, original$parquet_file)
  Sys.setFileTime(paths, as.POSIXct("2026-12-20 10:00:00", tz = "UTC"))
  modified <- file.mtime(paths)
  drop_padded_codes(parquet_dir)
  empresas <- collect_table("empresas", month = "2026-09", dir = dir)
  expect_identical(empresas$cnpj_basico, "00012345")

  built <- record_build("2026-09", tables = tables, dir = dir)
  expect_match(built$messages, "Skipping 2 files", all = FALSE)
  expect_no_match(built$messages, "Converting")
  expect_length(padded_message(built$messages), 0)
  expect_length(built$warnings, 0)
  expect_identical(built$manifest$padded_codes, c(NA_real_, NA_real_))
  others <- setdiff(names(original), "padded_codes")
  expect_equal(built$manifest[others], original[others])
  expect_identical(file.mtime(paths), modified)

  # Rows added later have the count, next to the rows without it.
  drop_padded_codes(parquet_dir)
  built <- record_build("2026-09", tables = c(tables, "simples"), dir = dir)
  expect_identical(
    grep("Converting", built$messages, value = TRUE),
    grep("Simples.zip", built$messages, value = TRUE, fixed = TRUE)
  )
  expect_identical(file.mtime(paths), modified)
  saved <- utils::read.csv(file.path(parquet_dir, "manifest.csv"))
  expect_named(saved, names(original))
  expect_identical(saved$table, c("empresas", "simples", "cnaes"))
  expect_equal(saved$padded_codes, c(NA, 0, NA))
  expect_equal(nrow(collect_table("simples", dir = dir)), 8)
  expect_equal(collect_table("empresas", dir = dir), empresas)
})

# Interrupted builds ---------------------------------------------------------

test_that("the manifest marks a table complete only with its last file", {
  dir <- local_month_dir(extra = c(empresas = "Empresas1.zip"))
  states <- record_manifests(dir)
  built <- record_build("2026-09", tables = c("empresas", "cnaes"), dir = dir)
  # Cnaes.zip comes between the two files of empresas in the listing.
  expect_identical(
    states(),
    list(
      "Empresas0.zip FALSE",
      c("Empresas0.zip FALSE", "Cnaes.zip TRUE"),
      c("Empresas0.zip TRUE", "Cnaes.zip TRUE", "Empresas1.zip TRUE")
    )
  )
  expect_identical(built$manifest$table_complete, rep(TRUE, 3))
})

test_that("an interrupted build continues with the missing file", {
  dir <- local_month_dir(extra = c(empresas = "Empresas1.zip"))
  repair <- break_archive(file.path(dir, "2026-09", "Empresas1.zip"))
  fail_build("2026-09", tables = "empresas", dir = dir)
  expect_identical(completeness(saved_manifest(dir)), "Empresas0.zip FALSE")
  expect_incomplete(cnpj_tbl("empresas", dir = dir), "empresas", "2026-09")

  # The build of another table does not change the rows of this one.
  record_build("2026-09", tables = "cnaes", dir = dir)
  expect_identical(
    completeness(saved_manifest(dir)),
    c("Empresas0.zip FALSE", "Cnaes.zip TRUE")
  )

  repair()
  built <- record_build("2026-09", tables = "empresas", dir = dir)
  converted <- grep("Converting", built$messages, value = TRUE)
  expect_length(converted, 1)
  expect_match(converted, "Empresas1.zip", fixed = TRUE)
  expect_identical(
    completeness(built$manifest),
    c("Empresas0.zip TRUE", "Empresas1.zip TRUE")
  )
  expect_equal(nrow(collect_table("empresas", dir = dir)), 2)
})

test_that("a rebuild that stops midway leaves the table incomplete", {
  dir <- local_month_dir(extra = c(empresas = "Empresas1.zip"))
  record_build("2026-09", tables = c("empresas", "cnaes"), dir = dir)
  repair <- break_archive(file.path(dir, "2026-09", "Empresas1.zip"))
  fail_build("2026-09", tables = "empresas", dir = dir, overwrite = TRUE)
  # The old version of Empresas1.zip is not part of the new build.
  expect_identical(
    completeness(saved_manifest(dir)),
    c("Empresas0.zip FALSE", "Cnaes.zip TRUE")
  )
  expect_incomplete(cnpj_tbl("empresas", dir = dir), "empresas", "2026-09")

  # A new call converts the file that the rebuild did not reach, even without
  # `overwrite`, so the table never mixes old and new files.
  repair()
  built <- record_build("2026-09", tables = "empresas", dir = dir)
  converted <- grep("Converting", built$messages, value = TRUE)
  expect_length(converted, 1)
  expect_match(converted, "Empresas1.zip", fixed = TRUE)
  expect_identical(built$manifest$table_complete, c(TRUE, TRUE))
  expect_equal(nrow(collect_table("empresas", dir = dir)), 2)
})

test_that("a manifest that fails on the last file leaves the table incomplete", {
  dir <- local_month_dir(extra = c(empresas = "Empresas1.zip"))
  manifest_path <- file.path(dir, "2026-09", "parquet", "manifest.csv")
  rename <- base::file.rename
  writes <- 0
  local_mocked_bindings(
    file.rename = function(from, to) {
      if (identical(to, manifest_path)) {
        writes <<- writes + 1
        if (writes == 2) {
          return(FALSE)
        }
      }
      return(rename(from, to))
    },
    .package = "base"
  )
  expect_error(
    record_build("2026-09", tables = "empresas", dir = dir),
    "Could not publish the manifest"
  )
  expect_identical(completeness(saved_manifest(dir)), "Empresas0.zip FALSE")
  expect_incomplete(cnpj_tbl("empresas", dir = dir), "empresas", "2026-09")
  built <- record_build("2026-09", tables = "empresas", dir = dir)
  expect_identical(built$manifest$table_complete, c(TRUE, TRUE))
})

test_that("a rebuild that fails on its first file keeps the previous table", {
  dir <- local_month_dir(extra = c(empresas = "Empresas1.zip"))
  original <- record_build("2026-09", tables = "empresas", dir = dir)$manifest
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  manifest_path <- file.path(parquet_dir, "manifest.csv")
  saved <- file_bytes(manifest_path)
  break_archive(file.path(dir, "2026-09", "Empresas0.zip"))
  fail_build("2026-09", tables = "empresas", dir = dir, overwrite = TRUE)

  expect_identical(file_bytes(manifest_path), saved)
  expect_identical(
    completeness(saved_manifest(dir)),
    c("Empresas0.zip TRUE", "Empresas1.zip TRUE")
  )
  paths <- file.path(parquet_dir, original$parquet_file)
  expect_identical(unname(tools::md5sum(paths)), original$md5)
  expect_equal(nrow(collect_table("empresas", dir = dir)), 2)
})

test_that("a rebuild drops a file that left the listing, even if it stops", {
  extra <- c(empresas = "Empresas1.zip", empresas = "Empresas2.zip")
  dir <- local_month_dir(extra = extra)
  record_build("2026-09", tables = "empresas", dir = dir)
  listing_path <- file.path(dir, "2026-09", "files.csv")
  original <- file_bytes(listing_path)
  listing <- utils::read.csv(listing_path)
  listing <- listing[listing$file != "Empresas2.zip", ]
  utils::write.csv(listing, listing_path, row.names = FALSE)
  repair <- break_archive(file.path(dir, "2026-09", "Empresas1.zip"))
  fail_build("2026-09", tables = "empresas", dir = dir, overwrite = TRUE)
  expect_identical(completeness(saved_manifest(dir)), "Empresas0.zip FALSE")

  # The file returns to the listing. Its Parquet file is from the older build.
  repair()
  writeBin(original, listing_path)
  built <- record_build("2026-09", tables = "empresas", dir = dir)
  converted <- grep("Converting", built$messages, value = TRUE)
  expect_length(converted, 2)
  expect_match(converted, "Empresas2.zip", fixed = TRUE, all = FALSE)
  expect_identical(built$manifest$table_complete, rep(TRUE, 3))
})

test_that("a complete table never has a file that left the listing", {
  dir <- local_month_dir(
    extra = c(empresas = "Empresas1.zip", empresas = "Empresas2.zip")
  )
  record_build("2026-09", tables = "empresas", dir = dir)
  path <- file.path(dir, "2026-09", "files.csv")
  listing <- utils::read.csv(path)
  listing <- listing[listing$file != "Empresas2.zip", ]
  utils::write.csv(listing, path, row.names = FALSE)

  states <- record_manifests(dir)
  record_build("2026-09", tables = "empresas", dir = dir, overwrite = TRUE)
  expect_length(states(), 2)
  # The table is incomplete with or without the row of the old file.
  expect_match(states()[[1]], " FALSE$")
  expect_identical(
    states()[[2]],
    c("Empresas0.zip TRUE", "Empresas1.zip TRUE")
  )
})

test_that("a manifest without table_complete is read and then completed", {
  dir <- local_month_dir(extra = c(empresas = "Empresas1.zip"))
  tables <- c("empresas", "cnaes")
  record_build("2026-09", tables = tables, dir = dir)
  drop_manifest_column(file.path(dir, "2026-09", "parquet"), "table_complete")
  expect_no_warning(con <- cnpj_connect(dir = dir))
  expect_setequal(DBI::dbListTables(con), tables)
  DBI::dbDisconnect(con, shutdown = TRUE)
  expect_equal(nrow(collect_table("empresas", dir = dir)), 2)

  built <- record_build("2026-09", tables = "empresas", dir = dir)
  expect_match(built$messages, "Skipping 2 files", all = FALSE)
  expect_no_match(built$messages, "Converting")
  # The table that was not selected stays unknown, and can be read.
  expect_identical(
    completeness(saved_manifest(dir)),
    c("Empresas0.zip TRUE", "Cnaes.zip NA", "Empresas1.zip TRUE")
  )
  expect_no_warning(cnaes <- collect_table("cnaes", dir = dir))
  expect_equal(nrow(cnaes), 1)
})

# Simultaneous builds --------------------------------------------------------

test_that("a build stops and changes nothing while another one is running", {
  dir <- local_month_dir()
  record_build("2026-09", tables = "cnaes", dir = dir)
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  manifest_path <- file.path(parquet_dir, "manifest.csv")
  leave_tmp_files(parquet_dir)
  other <- lock_elsewhere(file.path(dir, "2026-09"))
  expect_true(other$locked)
  saved <- file_bytes(manifest_path)
  state <- parquet_state(parquet_dir)

  # One build has a file to convert and the other has none.
  for (table in c("motivos", "cnaes")) {
    err <- tryCatch(
      record_build("2026-09", tables = table, dir = dir),
      error = identity
    )
    expect_s3_class(err, "error")
    if (inherits(err, "error")) {
      expect_match(
        conditionMessage(err),
        "another\\s+build"
      )
      expect_match(conditionMessage(err), "again")
    }
    expect_identical(file_bytes(manifest_path), saved, info = table)
    expect_identical(parquet_state(parquet_dir), state, info = table)
  }

  # The tables already built can be read.
  expect_equal(nrow(collect_table("cnaes", dir = dir)), 1)

  # The lock of a killed build does not block the next one.
  other$kill()
  built <- record_build("2026-09", tables = "motivos", dir = dir)
  expect_equal(built$manifest$rows, 1)
  expect_identical(saved_manifest(dir)$table, c("cnaes", "motivos"))
})

test_that("a build blocks others until it returns or fails", {
  dir <- local_month_dir()
  month_dir <- file.path(dir, "2026-09")
  free <- list()
  build <- function(table) {
    free <<- list()
    return(withCallingHandlers(
      cnpj_build("2026-09", tables = table, dir = dir),
      message = function(m) {
        step <- regmatches(
          conditionMessage(m),
          regexpr("Skipping|Converting|Built", conditionMessage(m))
        )
        if (length(step) == 1L) {
          free[[step]] <<- is_free(month_dir)
        }
        invokeRestart("muffleMessage")
      }
    ))
  }
  build("cnaes")
  expect_identical(free, list(Converting = FALSE, Built = FALSE))
  expect_true(is_free(month_dir))
  build("cnaes")
  expect_identical(free, list(Skipping = FALSE, Built = FALSE))
  expect_true(is_free(month_dir))

  repair <- break_archive(file.path(month_dir, "Motivos.zip"))
  expect_error(build("motivos"), "integrity check")
  expect_identical(free, list(Converting = FALSE))
  expect_true(is_free(month_dir))
  repair()
  expect_equal(build("motivos")$rows, 1)
})

test_that("builds of other months and of ECF snapshots are not blocked", {
  local_ecf_server()
  dir <- local_month_dir()
  file.copy(
    file.path(local_month_dir("2026-10"), "2026-10"),
    dir,
    recursive = TRUE
  )
  download_ecf(dir)

  month <- lock_elsewhere(file.path(dir, "2026-09"))
  expect_error(
    record_build("2026-09", tables = "cnaes", dir = dir),
    "another\\s+build"
  )
  built <- record_build("2026-10", tables = "cnaes", dir = dir)
  expect_identical(built$manifest$month, "2026-10")
  expect_equal(sum(build_ecf(dir)$rows), 23)
  month$kill()

  lock_elsewhere(file.path(dir, "ecf", "2026-12"))
  expect_error(build_ecf(dir, overwrite = TRUE), "another\\s+build")
  built <- record_build("2026-09", tables = "cnaes", dir = dir)
  expect_identical(built$manifest$month, "2026-09")
})

# Replaced ZIPs --------------------------------------------------------------

test_that("a monthly ZIP replaced by one of the same size is built again", {
  dir <- local_month_dir()
  tables <- c("cnaes", "motivos")
  zip <- replace_month_archive(dir, "Cnaes.zip", "0000001;Activity A\n")
  before <- file.info(zip)
  first <- record_build("2026-09", tables = tables, dir = dir)$manifest

  replace_month_archive(dir, "Cnaes.zip", "0000001;Activity B\n")
  Sys.setFileTime(zip, before$mtime)
  expect_identical(file.size(zip), before$size)
  expect_equal(file.mtime(zip), before$mtime)

  built <- record_build("2026-09", tables = tables, dir = dir)
  converted <- grep("Converting", built$messages, value = TRUE)
  expect_length(converted, 1)
  expect_match(converted, "Cnaes.zip", fixed = TRUE, all = FALSE)
  expect_identical(collect_table("cnaes", dir = dir)$descricao, "Activity B")
  # The CRC-32 of the two texts and of motivos.csv, computed with zlib.
  expect_identical(first$source_crc32, c("48c55ecd", "b47d34a7"))
  expect_identical(built$manifest$source_crc32, c("63e80d0e", "b47d34a7"))

  built <- record_build("2026-09", tables = tables, dir = dir)
  expect_match(built$messages, "Skipping 2 files", all = FALSE)
})

test_that("a ZIP with several CSVs is built again if any of them changes", {
  server <- local_ecf_server()
  dir <- withr::local_tempdir()
  download_ecf(dir)
  archive <- "entidades-lucro-presumido.zip"
  zip <- file.path(dir, "ecf", "2026-12", archive)
  # Older than the Parquet files, so that the time check finds no change.
  Sys.setFileTime(zip, Sys.time() - 3600)
  before <- file.info(zip)
  crc32 <- function(manifest) {
    value <- manifest$source_crc32[manifest$source_file == archive]
    return(unlist(strsplit(as.character(value), " ", fixed = TRUE)))
  }
  build_ecf(dir)
  expected <- c("0b78ee16", "1cb80b4d")
  entries <- lapply(ecf_archives[[archive]], fixture_text)

  # The first row of each CSV has another number of tax records.
  changes <- list(
    c("PRESUMIDO,1", "PRESUMIDO,7"),
    c("ARBITRADO,3", "ARBITRADO,8")
  )
  changed_crc32 <- c("a15924cb", "96ac89c9")
  for (i in 1:2) {
    entries[[i]] <- sub(changes[[i]][[1]], changes[[i]][[2]], entries[[i]])
    serve_ecf_zip(server, archive, entries, "2026-12-05 07:00:00")
    writeBin(server_bytes(server, ecf_folder, archive), zip)
    Sys.setFileTime(zip, before$mtime)
    expect_identical(file.size(zip), before$size)
    expect_equal(file.mtime(zip), before$mtime)

    built <- suppressWarnings(record_build(
      tables = "regime_tributario",
      dir = dir
    ))
    converted <- grep("Converting", built$messages, value = TRUE)
    expect_length(converted, 1)
    expect_match(converted, archive, fixed = TRUE, all = FALSE)
    expected[[i]] <- changed_crc32[[i]]
    expect_identical(crc32(built$manifest), expected)
    rows <- collect_table("regime_tributario", dir = dir)
    expect_true(c(7L, 8L)[[i]] %in% rows$quantidade_de_escrituracoes)
  }
})

test_that("the CRC-32 ignores the comment of the ZIP and options for unzip", {
  dir <- local_month_dir()
  zip <- file.path(dir, "2026-09", "Cnaes.zip")
  # The comment looks like a line in the listing of the archive.
  comment <- charToRaw(
    "      88  Defl:N       22  75% 11-15-2026 07:12 deadbeef  other.csv"
  )
  bytes <- file_bytes(zip)
  # Without a comment, a ZIP ends with the comment length in two bytes.
  expect_identical(utils::tail(bytes, 2), as.raw(c(0, 0)))
  size <- as.raw(c(length(comment), 0))
  writeBin(c(utils::head(bytes, -2), size, comment), zip)
  path <- file.path(dir, "2026-09", "files.csv")
  listing <- utils::read.csv(path)
  listing$size[listing$file == "Cnaes.zip"] <- file.size(zip)
  utils::write.csv(listing, path, row.names = FALSE)

  # unzip reads options from these variables. With -z it prints only the comment,
  # and with -T it prints nothing.
  for (options in list(c(UNZIP = ""), c(UNZIP = "-z"), c(UNZIPOPT = "-T"))) {
    withr::with_envvar(options, {
      built <- record_build(
        "2026-09",
        tables = "cnaes",
        dir = dir,
        overwrite = TRUE
      )
      expect_identical(built$manifest$source_crc32, "d2960381")
      expect_identical(Sys.getenv(names(options), names = TRUE), options)
    })
  }
})

test_that("a build stops if it cannot read the CRC-32 of a ZIP", {
  dir <- local_month_dir()
  run <- base::system2
  local_mocked_bindings(
    system2 = function(command, args, ...) {
      if (any(startsWith(args, "-v"))) {
        return("another format")
      }
      return(run(command, args, ...))
    },
    .package = "base"
  )
  expect_error(
    record_build("2026-09", tables = "cnaes", dir = dir),
    "CRC-32.*Cnaes.zip"
  )
  expect_false(file.exists(file.path(dir, "2026-09/parquet/manifest.csv")))
})

test_that("a month built before source_crc32 existed is not converted again", {
  dir <- local_month_dir()
  tables <- c("empresas", "cnaes")
  original <- record_build("2026-09", tables = tables, dir = dir)$manifest
  expect_identical(original$source_crc32, c("09842eb2", "d2960381"))
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  manifest_path <- file.path(parquet_dir, "manifest.csv")
  paths <- file.path(parquet_dir, original$parquet_file)
  Sys.setFileTime(paths, as.POSIXct("2026-12-20 10:00:00", tz = "UTC"))
  modified <- file.mtime(paths)
  skip_build <- function() {
    built <- record_build("2026-09", tables = tables, dir = dir)
    expect_match(built$messages, "Skipping 2 files", all = FALSE)
    expect_no_match(built$messages, "Converting")
    expect_identical(file.mtime(paths), modified)
    return(built$manifest)
  }

  # An unchanged month keeps its manifest.
  saved <- file_bytes(manifest_path)
  expect_identical(skip_build(), original)
  expect_identical(file_bytes(manifest_path), saved)

  drop_manifest_column(parquet_dir, "source_crc32")
  expect_equal(nrow(collect_table("empresas", dir = dir)), 1)
  # The first build finds no column, and the second one finds NA in it.
  for (i in 1:2) {
    manifest <- skip_build()
    expect_identical(manifest$source_crc32, c(NA_character_, NA_character_))
    others <- setdiff(names(original), "source_crc32")
    expect_equal(manifest[others], original[others])
    saved <- saved_manifest(dir)
    expect_named(saved, names(original))
    expect_true(all(is.na(saved$source_crc32)))
    expect_equal(nrow(collect_table("empresas", dir = dir)), 1)
  }

  built <- record_build(
    "2026-09",
    tables = "cnaes",
    dir = dir,
    overwrite = TRUE
  )
  expect_identical(built$manifest$source_crc32, "d2960381")
})

# Temporary files of killed builds -------------------------------------------

test_that("a build deletes the temporary files that a killed build left", {
  dir <- local_month_dir()
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  tmp_root <- file.path(parquet_dir, ".tmp")
  # The first build converts a file and the second one only skips it.
  for (step in c("Converting", "Skipping")) {
    tmp <- leave_tmp_files(parquet_dir)
    left <- NULL
    withCallingHandlers(
      cnpj_build("2026-09", tables = "cnaes", dir = dir),
      message = function(m) {
        if (grepl(step, conditionMessage(m))) {
          left <<- file.exists(tmp$deleted)
        }
        invokeRestart("muffleMessage")
      }
    )
    # The space is free before the conversion starts.
    expect_identical(left, rep(FALSE, length(tmp$deleted)), info = step)
    expect_setequal(
      list.files(tmp_root, all.files = TRUE, no.. = TRUE),
      c("file1a2b", "previous-1a2b.parquet")
    )
    expect_identical(
      vapply(tmp$kept, readLines, character(1), USE.NAMES = FALSE),
      basename(tmp$kept)
    )
    unlink(tmp_root, recursive = TRUE)
  }
})

test_that("clearing temporary files does not follow symbolic links", {
  skip_on_os("windows")
  dir <- local_month_dir()
  tmp_root <- file.path(dir, "2026-09", "parquet", ".tmp")
  outside <- withr::local_tempdir()
  file <- file.path(outside, "file.csv")
  writeLines("mine", file)
  build <- function() record_build("2026-09", tables = "cnaes", dir = dir)

  # Links in place of a build folder and inside of one.
  dir.create(file.path(tmp_root, "build-1a2b"), recursive = TRUE)
  file.symlink(outside, file.path(tmp_root, "build-3c4d"))
  file.symlink(outside, file.path(tmp_root, "build-1a2b", "link"))
  build()
  expect_false(dir.exists(tmp_root))
  expect_identical(readLines(file), "mine")

  # The temporary directory itself is a link, for example to another disk. A
  # folder there may belong to something else.
  file.symlink(outside, tmp_root)
  dir.create(file.path(outside, "build-1a2b"))
  unlink(file.path(dir, "2026-09", "parquet", "manifest.csv"))
  build()
  expect_setequal(list.files(outside), c("build-1a2b", "file.csv"))
})

# ECF snapshots --------------------------------------------------------------

test_that("cnpj_build() converts the ECF tax regime ZIPs", {
  local_ecf_server()
  dir <- withr::local_tempdir()
  download_ecf(dir)
  manifest <- build_ecf(dir)
  snapshot_dir <- file.path(dir, "ecf", "2026-12")
  parquet_dir <- file.path(snapshot_dir, "parquet")

  expect_named(manifest, names(cnpj_manifest_columns))
  manifest <- manifest[order(manifest$source_file), ]
  rownames(manifest) <- NULL
  names <- sub("[.]zip$", "", names(ecf_archives))
  paths <- file.path(
    parquet_dir,
    "regime_tributario",
    paste0(names, ".parquet")
  )
  expect_true(all(file.exists(paths)))
  expect_equal(
    manifest,
    data.frame(
      month = "2026-12",
      table = "regime_tributario",
      source_file = names(ecf_archives),
      source_bytes = file.size(file.path(snapshot_dir, names(ecf_archives))),
      # The CRC-32 of the CSV fixtures, computed with zlib.
      source_crc32 = c("2c9db621", "0b78ee16 1cb80b4d", "56e36339"),
      parquet_file = paste0("regime_tributario/", names, ".parquet"),
      parquet_bytes = file.size(paths),
      # Lucro Presumido has two CSVs, with 3 and 6 rows.
      rows = c(5, 9, 9),
      invalid_dates = 0,
      nul_bytes = 0,
      duplicate_rows = 0,
      blank_rows = 0,
      padded_codes = 0,
      table_complete = TRUE,
      md5 = unname(tools::md5sum(paths))
    )
  )
  saved <- utils::read.csv(file.path(parquet_dir, "manifest.csv"))
  expect_named(saved, names(manifest))
  expect_equal(saved[order(saved$source_file), ], manifest, ignore_attr = TRUE)

  for (i in seq_along(paths)) {
    expect_identical(
      sort_ecf(read_parquet(paths[[i]])),
      expected_ecf_rows(names(ecf_archives[[i]])),
      info = names[[i]]
    )
  }

  # The snapshot holds nothing else, and there is no month folder.
  expect_identical(list.files(dir), "ecf")
  expect_setequal(
    list.files(snapshot_dir),
    c(names(ecf_archives), "files.csv", "parquet")
  )
  expect_setequal(
    setdiff(
      list.files(parquet_dir, all.files = TRUE, no.. = TRUE),
      ".lock"
    ),
    c("regime_tributario", "manifest.csv")
  )
  expect_length(list.files(file.path(parquet_dir, "regime_tributario")), 3)
})

test_that("the tax regime Parquet has the types of the schema", {
  local_ecf_server()
  dir <- withr::local_tempdir()
  download_ecf(dir)
  build_ecf(dir)
  paths <- list.files(
    file.path(dir, "ecf", "2026-12", "parquet", "regime_tributario"),
    full.names = TRUE
  )
  expect_length(paths, 3)
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  schema <- cnpj_schema("regime_tributario")
  for (path in paths) {
    types <- DBI::dbGetQuery(
      con,
      paste0(
        "DESCRIBE SELECT * FROM read_parquet(",
        DBI::dbQuoteString(con, path),
        ")"
      )
    )
    expect_identical(types$column_name, schema$column, info = path)
    expect_identical(types$column_type, schema$type, info = path)
  }
  arbitrado <- read_parquet(paths[[1]])
  expect_type(arbitrado$ano, "integer")
  expect_type(arbitrado$quantidade_de_escrituracoes, "integer")
  # Lucro Arbitrado.csv ends its lines with CRLF.
  text <- c(names(arbitrado), unlist(arbitrado))
  expect_false(any(grepl("\r", text, fixed = TRUE)))
})

# Builds Lucro Presumido from the CSVs given, next to the other two fixtures.
# Returns the manifest row and the rows stored.
build_presumido <- function(entries, env = parent.frame()) {
  server <- local_ecf_server(env = env)
  archive <- "entidades-lucro-presumido.zip"
  serve_ecf_zip(server, archive, entries, "2026-12-05 07:00:00")
  dir <- withr::local_tempdir(.local_envir = env)
  download_ecf(dir)
  manifest <- build_ecf(dir)
  row <- manifest[manifest$source_file == archive, ]
  path <- file.path(dir, "ecf", "2026-12", "parquet", row$parquet_file)
  return(list(manifest = row, data = sort_ecf(read_parquet(path))))
}

test_that("CSVs of one ZIP may differ in line endings and in the last newline", {
  built <- build_presumido(list(
    "Lucro Presumido 2022.csv" = sub(
      "\n$",
      "",
      ecf_csv("2022,11.000.011/0001-00,0,LUCRO PRESUMIDO,1")
    ),
    "Lucro Presumido 2023.csv" = ecf_csv(
      "2023,11.000.011/0001-00,0,LUCRO PRESUMIDO,1",
      eol = "\r\n"
    ),
    "Lucro Presumido 2024.csv" = ecf_csv(
      "2024,11.000.011/0001-00,0,LUCRO PRESUMIDO,1"
    )
  ))
  expect_equal(built$manifest$rows, 3)
  expect_identical(built$data$ano, 2022:2024)
  expect_identical(built$data$forma_de_tributacao, rep("LUCRO PRESUMIDO", 3))
  expect_identical(built$data$quantidade_de_escrituracoes, rep(1L, 3))
})

test_that("empty integers become NA and text keeps the source's characters", {
  built <- build_presumido(list(
    "Lucro Presumido 2024.csv" = ecf_csv(
      "2024,11.000.011/0001-00,0,LUCRO PRESUMIDO,",
      ",12.000.012/0001-00,,LUCRO PRESUMIDO,2",
      # ECF fields are not quoted, so a quote is part of the value.
      "2024,13.000.013/0001-00,000100,\"LUCRO\" PRESUMIDO,1",
      "2024,14.000.014/0001-00,0,\"LUCRO PRESUMIDO\",1"
    )
  ))
  data <- built$data[order(built$data$cnpj), ]
  expect_identical(data$ano, c(2024L, NA, 2024L, 2024L))
  expect_identical(data$quantidade_de_escrituracoes, c(NA, 2L, 1L, 1L))
  expect_identical(data$cnpj_da_scp, c("0", "", "000100", "0"))
  expect_identical(
    data$forma_de_tributacao,
    c(
      "LUCRO PRESUMIDO",
      "LUCRO PRESUMIDO",
      "\"LUCRO\" PRESUMIDO",
      "\"LUCRO PRESUMIDO\""
    )
  )
})

test_that("multibyte UTF-8 characters survive in files read in chunks", {
  # About 2 MB of two-byte characters, more than the build reads at once. The
  # row length is odd, so a chunk is bound to end inside a character.
  n <- 20000L
  regime <- strrep("\u00c9", 40)
  rows <- sprintf("2024,%018d,0,%s,1", seq_len(n), enc2utf8(regime))
  expect_gt(sum(nchar(rows, type = "bytes")), 2 * 1024^2)
  built <- build_presumido(list("Lucro Presumido 2024.csv" = ecf_csv(rows)))
  expect_equal(built$manifest$rows, n)
  expect_identical(unique(built$data$forma_de_tributacao), regime)
})

test_that("ECF duplicates and blank rows follow the rules within each ZIP", {
  built <- build_presumido(list(
    "Lucro Presumido 2023.csv" = ecf_csv(
      # Exact copies in one CSV and across the CSVs of the ZIP.
      "2023,11.000.011/0001-00,0,LUCRO PRESUMIDO,1",
      "2023,11.000.011/0001-00,0,LUCRO PRESUMIDO,1",
      # Blank rows that repeat the key of a complete row.
      "2023,12.000.012/0001-00,0,LUCRO PRESUMIDO,1",
      "2023,12.000.012/0001-00,0,,0",
      "2023,12.000.012/0001-00,0,,",
      # A blank row alone is kept.
      "2023,13.000.013/0001-00,0,,0"
    ),
    "Lucro Presumido 2024.csv" = ecf_csv(
      "2023,11.000.011/0001-00,0,LUCRO PRESUMIDO,1",
      # Conflicts are kept.
      "2023,14.000.014/0001-00,0,LUCRO PRESUMIDO,1",
      "2023,14.000.014/0001-00,0,LUCRO PRESUMIDO,2"
    )
  ))
  expect_equal(built$manifest$rows, 5)
  expect_equal(built$manifest$duplicate_rows, 2)
  expect_equal(built$manifest$blank_rows, 2)
  expect_identical(
    built$data$cnpj,
    sprintf("%d.000.0%d/0001-00", c(11:14, 14L), c(11:14, 14L))
  )
  expect_identical(
    built$data$quantidade_de_escrituracoes,
    c(1L, 1L, 0L, 1L, 2L)
  )
})

test_that("a CSV with another header stops the build and publishes nothing", {
  row <- "2024,11.000.011/0001-00,0,LUCRO PRESUMIDO,1"
  layouts <- list(
    renamed = c(sub("cnpj_da_scp", "cod_scp", ecf_header), row),
    missing = c(
      sub(",quantidade_de_escrituracoes", "", ecf_header),
      sub(",1$", "", row)
    ),
    extra = c(paste0(ecf_header, ",uf"), paste0(row, ",SP")),
    reordered = c(
      sub("cnpj,cnpj_da_scp", "cnpj_da_scp,cnpj", ecf_header),
      "2024,0,11.000.011/0001-00,LUCRO PRESUMIDO,1"
    ),
    absent = row
  )
  server <- local_ecf_server()
  archive <- "entidades-lucro-presumido.zip"
  fresh_dir <- withr::local_tempdir()
  built_dir <- withr::local_tempdir()
  download_ecf(built_dir)
  original <- build_ecf(built_dir)
  original <- original[original$source_file == archive, ]
  output <- file.path("ecf", "2026-12", "parquet", original$parquet_file)

  for (i in seq_along(layouts)) {
    info <- names(layouts)[[i]]
    # The first CSV of the ZIP is valid.
    serve_ecf_zip(
      server,
      archive,
      list(
        "Lucro Presumido 2023.csv" = fixture_text("lucro_presumido_2023.csv"),
        "Lucro Presumido 2024.csv" = paste0(layouts[[i]], "\n", collapse = "")
      ),
      paste0("2026-12-0", i, " 07:00:00")
    )
    for (dir in c(fresh_dir, built_dir)) {
      download_ecf(dir)
      err <- tryCatch(build_ecf(dir, overwrite = TRUE), error = identity)
      expect_s3_class(err, "error")
      message <- conditionMessage(err)
      expect_match(message, archive, fixed = TRUE, info = info)
      expect_match(
        message,
        "Lucro Presumido 2024.csv",
        fixed = TRUE,
        info = info
      )
      expect_no_match(message, "Lucro Presumido 2023.csv", fixed = TRUE)
      parquet_dir <- file.path(dir, "ecf", "2026-12", "parquet")
      expect_false(dir.exists(file.path(parquet_dir, ".tmp")), info = info)
    }

    expect_false(file.exists(file.path(fresh_dir, output)), info = info)
    manifest <- file.path(fresh_dir, "ecf", "2026-12", "parquet/manifest.csv")
    if (file.exists(manifest)) {
      expect_false(archive %in% utils::read.csv(manifest)$source_file)
    }
    expect_identical(
      unname(tools::md5sum(file.path(built_dir, output))),
      original$md5,
      info = info
    )
    manifest <- utils::read.csv(
      file.path(built_dir, "ecf", "2026-12", "parquet", "manifest.csv")
    )
    # The build replaced Lucro Arbitrado before it stopped, so the manifest
    # lists only the files of the new build.
    expect_false(archive %in% manifest$source_file, info = info)
    expect_false(any(manifest$table_complete), info = info)
  }
})

test_that("cnpj_build() skips ECF files already built", {
  local_ecf_server()
  dir <- withr::local_tempdir()
  download_ecf(dir)
  original <- build_ecf(dir)
  paths <- file.path(dir, "ecf", "2026-12", "parquet", original$parquet_file)
  zips <- file.path(dir, "ecf", "2026-12", original$source_file)
  Sys.setFileTime(zips, as.POSIXct("2026-12-19 10:00:00", tz = "UTC"))
  Sys.setFileTime(paths, as.POSIXct("2026-12-20 10:00:00", tz = "UTC"))
  modified <- file.mtime(paths)
  expect_identical(build_ecf(dir), original)
  expect_identical(file.mtime(paths), modified)
  expect_identical(build_ecf(dir, overwrite = TRUE)$rows, original$rows)
  expect_true(all(file.mtime(paths) != modified))
})

test_that("cnpj_build() rebuilds an ECF file replaced by one of the same size", {
  archive <- "entidades-lucro-real.zip"
  # The last build of the old version runs before or after the source replaces
  # the file.
  for (build_after in c(FALSE, TRUE)) {
    info <- paste("build after the replacement:", build_after)
    server <- local_ecf_server()
    serve_real <- function(n, modified) {
      row <- paste0("2023,29.000.009/0001-00,0,LUCRO REAL,", n)
      entries <- list("Lucro Real.csv" = ecf_csv(row))
      return(serve_ecf_zip(server, archive, entries, modified))
    }
    dir <- withr::local_tempdir()

    serve_real(1, "2026-12-01 07:00:00")
    download_ecf(dir)
    if (!build_after) {
      first <- build_ecf(dir)
    }
    serve_real(2, "2026-12-03 07:00:00")
    if (build_after) {
      first <- build_ecf(dir)
    }
    download_ecf(dir)
    second <- build_ecf(dir)

    real <- second$source_file == archive
    path <- file.path(dir, "ecf", "2026-12", "parquet")
    path <- file.path(path, second$parquet_file[real])
    expect_identical(second$source_bytes, first$source_bytes, info = info)
    expect_identical(
      read_parquet(path)$quantidade_de_escrituracoes,
      2L,
      info = info
    )
  }
})

test_that("cnpj_build() selects the newest or an explicit ECF snapshot", {
  dir <- local_two_snapshots()
  # A folder without a listing is not a snapshot.
  dir.create(file.path(dir, "ecf", "2027-01"))
  expect_identical(build_ecf(dir)$month, rep("2026-12", 3))
  old <- build_ecf(dir, month = "2026-10")
  expect_identical(old$month, rep("2026-10", 3))
  expect_equal(old$rows[old$source_file == "entidades-lucro-real.zip"], 1)
})

test_that("cnpj_build() keeps the two sources in their own folders", {
  server <- local_ecf_server()
  serve_month(server, "2026-09", c("Cnaes.zip", "Empresas0.zip"))
  dir <- withr::local_tempdir()
  tables <- c("cnaes", "regime_tributario")
  suppressMessages(cnpj_download(tables = tables, dir = dir))
  server$listings <- character()

  # An explicit month has two meanings, even when both folders exist.
  for (month in c("2026-09", "2026-12")) {
    expect_error(
      cnpj_build(month, tables = tables, dir = dir),
      "latest",
      info = month
    )
  }
  expect_false(dir.exists(file.path(dir, "2026-09", "parquet")))
  expect_false(dir.exists(file.path(dir, "ecf", "2026-12", "parquet")))

  manifest <- suppressWarnings(suppressMessages(
    cnpj_build(tables = tables, dir = dir)
  ))
  expect_length(server$listings, 0)
  expect_named(manifest, names(cnpj_manifest_columns))
  manifest <- manifest[order(manifest$source_file), ]
  expect_identical(manifest$source_file, c("Cnaes.zip", names(ecf_archives)))
  expect_identical(manifest$month, c("2026-09", rep("2026-12", 3)))
  expect_equal(manifest$rows, c(1, 5, 9, 9))

  read_manifest <- function(...) {
    return(utils::read.csv(file.path(dir, ..., "parquet", "manifest.csv")))
  }
  expect_identical(read_manifest("2026-09")$table, "cnaes")
  expect_identical(
    read_manifest("ecf", "2026-12")$table,
    rep("regime_tributario", 3)
  )
  expect_setequal(list.files(dir), c("2026-09", "ecf"))
})

test_that("ECF build errors suggest a download that works", {
  tables <- "regime_tributario"
  server <- local_ecf_server()

  # Nothing downloaded, a snapshot that is not there, and an incomplete ZIP.
  empty <- withr::local_tempdir()
  other <- withr::local_tempdir()
  download_ecf(other)
  partial <- withr::local_tempdir()
  download_ecf(partial)
  zip <- file.path(partial, "ecf", "2026-12", "entidades-lucro-real.zip")
  writeBin(file_bytes(zip)[1:100], zip)
  cases <- list(
    list(dir = empty, month = "latest"),
    list(dir = other, month = "2026-10"),
    list(dir = partial, month = "latest"),
    list(dir = partial, month = "2026-12")
  )
  for (case in cases) {
    err <- tryCatch(
      cnpj_build(case$month, tables = tables, dir = case$dir),
      error = identity
    )
    expect_s3_class(err, "error")
    hints <- hinted_downloads(err)
    expect_length(hints, 1)
    expect_no_match(conditionMessage(err), "cnpj_months")
    for (hint in hints) {
      files <- run_hint(hint, case$dir)
      expect_setequal(files$file, names(ecf_archives))
      expect_identical(unique(files$month), "2026-12")
    }
    expect_equal(sum(build_ecf(case$dir)$rows), 23)
    if (identical(case$dir, partial)) {
      writeBin(file_bytes(zip)[1:100], zip)
    }
  }
})

test_that("an incomplete old snapshot does not suggest downloading it again", {
  dir <- local_two_snapshots()
  local_ecf_server()
  unlink(file.path(dir, "ecf", "2026-10", "entidades-lucro-real.zip"))
  err <- tryCatch(build_ecf(dir, month = "2026-10"), error = identity)
  expect_s3_class(err, "error")
  expect_match(
    conditionMessage(err),
    "entidades-lucro-real.zip",
    fixed = TRUE
  )
  # The source replaced those files, so only the current snapshot downloads.
  for (hint in hinted_downloads(err)) {
    expect_no_match(hint, "2026-10")
    expect_identical(unique(run_hint(hint, dir)$month), "2026-12")
  }
})

# Immune and exempt entities -------------------------------------------------

test_that("cnpj_build() converts the ZIP of immune and exempt entities", {
  local_ecf_server()
  dir <- withr::local_tempdir()
  download_ecf(dir, tables = "imunes_isentas")
  built <- record_build(tables = "imunes_isentas", dir = dir)
  # No period of the fixtures repeats a key.
  expect_length(built$warnings, 0)

  parquet_dir <- file.path(dir, "ecf", "2026-12", "parquet")
  parquet_file <- "imunes_isentas/entidades-imunes-e-isentas.parquet"
  path <- file.path(parquet_dir, parquet_file)
  expect_equal(
    built$manifest,
    data.frame(
      month = "2026-12",
      table = "imunes_isentas",
      source_file = imunes_archive,
      source_bytes = file.size(file.path(dir, "ecf/2026-12", imunes_archive)),
      # The CRC-32 of the CSV fixtures, computed with zlib.
      source_crc32 = "162fe728 e5f84921 b2b5c378",
      parquet_file = parquet_file,
      parquet_bytes = file.size(path),
      # The three CSVs have 5, 10 and 3 rows.
      rows = 18,
      invalid_dates = 0,
      nul_bytes = 0,
      duplicate_rows = 0,
      blank_rows = 0,
      padded_codes = 3,
      table_complete = TRUE,
      md5 = unname(tools::md5sum(path))
    )
  )
  saved <- utils::read.csv(file.path(parquet_dir, "manifest.csv"))
  expect_equal(saved, built$manifest)
  expect_setequal(
    setdiff(
      list.files(parquet_dir, recursive = TRUE, all.files = TRUE),
      ".lock"
    ),
    c(parquet_file, "manifest.csv")
  )

  data <- read_parquet(path)
  expect_equal(sort_ecf(data), expected_imunes_rows())
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  types <- DBI::dbGetQuery(
    con,
    paste0(
      "DESCRIBE SELECT * FROM read_parquet(",
      DBI::dbQuoteString(con, path),
      ")"
    )
  )
  schema <- cnpj_schema("imunes_isentas")
  expect_identical(types$column_name, schema$column)
  expect_identical(types$column_type, schema$type)
})

test_that("names of immune and exempt entities keep the source's bytes", {
  local_ecf_server()
  dir <- withr::local_tempdir()
  download_ecf(dir, tables = "imunes_isentas")
  record_build(tables = "imunes_isentas", dir = dir)
  data <- collect_table("imunes_isentas", dir = dir)
  name <- function(cnpj) {
    return(unique(data$razao_social[data$cnpj == cnpj]))
  }
  # A quote at the start is part of the name.
  expect_identical(
    name("41.000.001/0001-00"),
    "\"ALFA\" CENTRO DE APOIO FICTICIO"
  )
  expect_identical(name("41.000.002/0001-00"), "\"INSTITUTO BETA FICTICIO\"")
  # The accents are broken in the source, and the build does not repair them.
  expect_identical(
    charToRaw(name("41.000.003/0001-00")),
    c(
      charToRaw("ASSOCIAA"),
      as.raw(c(0xc2, 0x87)),
      charToRaw("A"),
      as.raw(c(0xc2, 0x83)),
      charToRaw("O GAMA FICTICIA")
    )
  )
  expect_identical(name("41.000.010/0002-00"), "ESCOLA FICTICIA N\u00ba 10")
  # The no-break space at the end stays.
  expect_identical(name("41.000.011/0001-00"), "LAR FICTICIO KAPA\u00a0")

  # A label that the source leaves empty is not a missing value.
  expect_identical(data$tipo_entidade[data$cod_tipo_entidade == "16"], "")
  expect_setequal(
    data$cod_scp[data$cnpj == "41.000.008/0001-00"],
    c("0", "42000001000100", "3000001000100")
  )
  expect_setequal(data$cod_scp[data$cnpj == "41.000.003/0001-00"], c("0", "1"))
})

test_that("periods of immune and exempt entities are day, month and year", {
  local_ecf_server()
  dir <- withr::local_tempdir()
  download_ecf(dir, tables = "imunes_isentas")
  record_build(tables = "imunes_isentas", dir = dir)
  data <- collect_table("imunes_isentas", dir = dir)
  expect_s3_class(data$dt_ini, "Date")
  expect_s3_class(data$dt_fin, "Date")
  expect_type(data$f0000_ano, "integer")

  split <- data[data$cnpj == "41.000.015/0001-00", ]
  expect_equal(split$dt_ini, as.Date(c("2023-01-01", "2023-09-01")))
  expect_equal(split$dt_fin, as.Date(c("2023-08-31", "2023-12-31")))
  same_start <- data[data$cnpj == "41.000.006/0001-00", ]
  expect_equal(same_start$dt_ini, as.Date(rep("2024-01-01", 2)))
  expect_equal(same_start$dt_fin, as.Date(c("2024-09-26", "2024-12-31")))
  regimes <- data[data$cnpj == "41.000.007/0001-00", ]
  expect_equal(regimes$dt_ini, as.Date(c("2024-01-01", "2024-09-01")))
  expect_identical(regimes$forma_trib, c("IMUNE DE IRPJ", "ISENTO DO IRPJ"))
})

test_that("cnae is padded only when it has six digits", {
  codes <- c(
    "161001",
    "111301",
    "0111301",
    "9499500",
    "11301",
    "94995000",
    "16100A",
    "1610-0",
    "16100 ",
    ""
  )
  row <- function(i) {
    cnpj <- sprintf("41.000.%03d/0001-00", i)
    # Other columns with six digits stay as they are.
    return(imunes_row(cnpj = cnpj, cod_scp = "199999", cnae = codes[i]))
  }
  built <- build_imunes(list(
    "imunes-e-isentas-2023-2024.csv" = imunes_csv(row(1:4)),
    "imunes-e-isentas-2025.csv" = imunes_csv(row(5:10))
  ))
  expect_identical(
    built$data$cnae[order(built$data$cnpj)],
    c("0161001", "0111301", codes[3:10])
  )
  expect_identical(unique(built$data$cod_scp), "199999")
  expect_equal(built$manifest$padded_codes, 2)
})

test_that("cnpj_build() reports the number of padded codes", {
  local_ecf_server()
  dir <- withr::local_tempdir()
  download_ecf(dir, tables = c("regime_tributario", "imunes_isentas"))
  built <- record_build(tables = "imunes_isentas", dir = dir)
  message <- padded_message(built$messages)
  expect_length(message, 1)
  expect_match(message, "\\b3 ([A-Za-z]+ )*codes\\b")
  expect_match(message, imunes_archive, fixed = TRUE)

  # Only the ZIP with padded codes is named.
  built <- record_build(
    tables = c("regime_tributario", "imunes_isentas"),
    dir = dir,
    overwrite = TRUE
  )
  expect_equal(
    built$manifest$padded_codes,
    ifelse(built$manifest$table == "imunes_isentas", 3, 0)
  )
  message <- padded_message(built$messages)
  expect_length(message, 1)
  expect_match(message, "\\b3 ([A-Za-z]+ )*codes\\b")
  expect_match(message, imunes_archive, fixed = TRUE)
  expect_no_match(message, "entidades-lucro")

  one <- build_imunes(list(
    "imunes-e-isentas-2025.csv" = imunes_csv(imunes_row(cnae = "161001"))
  ))
  message <- padded_message(one$messages)
  expect_length(message, 1)
  expect_match(message, "\\b1 ([A-Za-z]+ )*code\\b")
})

test_that("a build without padded codes does not mention them", {
  none <- build_imunes(list(
    "imunes-e-isentas-2025.csv" = imunes_csv(imunes_row(cnae = "0161001"))
  ))
  expect_equal(none$manifest$padded_codes, 0)
  expect_length(padded_message(none$messages), 0)

  local_ecf_server()
  dir <- withr::local_tempdir()
  download_ecf(dir)
  built <- record_build(tables = "regime_tributario", dir = dir)
  expect_equal(built$manifest$padded_codes, c(0, 0, 0))
  expect_length(padded_message(built$messages), 0)
})

test_that("invalid dates of immune and exempt entities become NA and count", {
  invalid <- c(
    "2024-01-31",
    "31/02/2024",
    "29/02/2023",
    "01/31/2024",
    "00/00/0000",
    "20240131",
    "31/01/24",
    "1/2/2024",
    "31/01/2024 00:00"
  )
  # Each invalid value goes once in each column.
  n <- length(invalid)
  cnpj <- sprintf("41.000.%03d/0001-00", seq_len(2 * n + 3))
  built <- build_imunes(list(
    "imunes-e-isentas-2023-2024.csv" = imunes_csv(
      imunes_row(cnpj = cnpj[1:n], dt_ini = invalid),
      imunes_row(cnpj = cnpj[n + 1:n], dt_fin = invalid)
    ),
    "imunes-e-isentas-2025.csv" = imunes_csv(
      # Leap day.
      imunes_row(cnpj = cnpj[2 * n + 1], dt_ini = "29/02/2024"),
      # An empty date is missing, not invalid.
      imunes_row(cnpj = cnpj[2 * n + 2], dt_fin = ""),
      # Both dates of one row.
      imunes_row(
        cnpj = cnpj[2 * n + 3],
        dt_ini = "31/02/2024",
        dt_fin = "2024-12-31"
      )
    )
  ))
  expect_equal(built$manifest$rows, 2 * n + 3)
  expect_equal(built$manifest$invalid_dates, 2 * n + 2)
  data <- built$data[order(built$data$cnpj), ]
  start <- as.Date("2024-01-01")
  end <- as.Date("2024-12-31")
  missing <- as.Date(NA)
  expect_equal(
    data$dt_ini,
    c(rep(missing, n), rep(start, n), as.Date("2024-02-29"), start, missing)
  )
  expect_equal(
    data$dt_fin,
    c(rep(end, n), rep(missing, n), end, missing, missing)
  )
  # 20 of the 42 dates of 21 rows.
  expect_match(
    built$messages,
    "21 rows, 20 invalid dates (47.62% of date values)",
    fixed = TRUE,
    all = FALSE
  )
})

test_that("duplicates and blank rows follow the rules for immune entities", {
  copy <- imunes_row(cnpj = "41.000.001/0001-00")
  complete <- imunes_row(cnpj = "41.000.002/0001-00")
  blank <- imunes_row(
    cnpj = "41.000.002/0001-00",
    razao_social = "",
    forma_trib = "",
    cod_tipo_entidade = "",
    tipo_entidade = "",
    sit_especial = "",
    cnae = "",
    cod_nat = "",
    f0000_ano = "0"
  )
  built <- build_imunes(list(
    # Exact copies in one CSV and across the CSVs of the ZIP.
    "imunes-e-isentas-2023-2024.csv" = imunes_csv(copy, copy, complete),
    "imunes-e-isentas-2025.csv" = imunes_csv(copy, blank)
  ))
  expect_equal(built$manifest$rows, 2)
  expect_equal(built$manifest$duplicate_rows, 2)
  expect_equal(built$manifest$blank_rows, 1)
  expect_identical(built$data$razao_social, rep("ENTIDADE FICTICIA", 2))
  expect_length(built$warnings, 0)
})

test_that("blank rows are matched by the dates stored, not the source text", {
  # Both dates are invalid, so both rows have the same key in the Parquet file.
  complete <- imunes_row(dt_ini = "31/02/2024")
  blank <- imunes_row(
    dt_ini = "2024-01-31",
    razao_social = "",
    forma_trib = "",
    cod_tipo_entidade = "",
    tipo_entidade = "",
    sit_especial = "",
    cnae = "",
    cod_nat = "",
    f0000_ano = "0"
  )
  built <- build_imunes(list(
    "imunes-e-isentas-2025.csv" = imunes_csv(complete, blank)
  ))
  expect_equal(built$manifest$rows, 1)
  expect_equal(built$manifest$blank_rows, 1)
  expect_equal(built$manifest$invalid_dates, 2)
  expect_length(built$warnings, 0)
})

test_that("the old layout of the immune and exempt ZIP stops the build", {
  layouts <- list(
    # The CSV that the source published until December 2026.
    "Imunes e Isentas.csv" = ecf_csv(
      "2024,41.000.001/0001-00,0,ISENTO DO IRPJ,1"
    ),
    # The new columns with another delimiter.
    "imunes-e-isentas-2025.csv" = gsub("|", ",", imunes_csv(), fixed = TRUE)
  )
  server <- local_ecf_server()
  for (i in seq_along(layouts)) {
    csv <- names(layouts)[[i]]
    serve_ecf_zip(
      server,
      imunes_archive,
      layouts[i],
      paste0("2026-12-0", i, " 07:00:00")
    )
    dir <- withr::local_tempdir()
    download_ecf(dir, tables = "imunes_isentas")
    err <- tryCatch(
      record_build(tables = "imunes_isentas", dir = dir),
      error = identity
    )
    expect_s3_class(err, "error")
    expect_match(conditionMessage(err), imunes_archive, fixed = TRUE)
    expect_match(conditionMessage(err), csv, fixed = TRUE)
    parquet_dir <- file.path(dir, "ecf", "2026-12", "parquet")
    expect_length(list.files(parquet_dir, recursive = TRUE), 0)
  }
})

test_that("a snapshot built before imunes_isentas existed gains the table", {
  server <- local_ecf_server()
  dir <- withr::local_tempdir()
  download_ecf(dir)
  original <- build_ecf(dir)
  snapshot_dir <- file.path(dir, "ecf", "2026-12")
  parquet_dir <- file.path(snapshot_dir, "parquet")
  paths <- file.path(parquet_dir, original$parquet_file)
  zips <- file.path(snapshot_dir, original$source_file)
  Sys.setFileTime(zips, as.POSIXct("2026-12-19 10:00:00", tz = "UTC"))
  Sys.setFileTime(paths, as.POSIXct("2026-12-20 10:00:00", tz = "UTC"))
  modified <- file.mtime(paths)
  # The listing and the manifest as the earlier version wrote them.
  listing <- utils::read.csv(file.path(snapshot_dir, "files.csv"))
  listing$table[listing$file == imunes_archive] <- NA
  utils::write.csv(
    listing,
    file.path(snapshot_dir, "files.csv"),
    row.names = FALSE
  )
  drop_padded_codes(parquet_dir)
  regime <- collect_table("regime_tributario", dir = dir)
  expect_identical(regime, expected_ecf_rows())

  built <- record_build(tables = "regime_tributario", dir = dir)
  expect_match(built$messages, "Skipping 3 files", all = FALSE)
  expect_no_match(built$messages, "Converting")
  expect_length(padded_message(built$messages), 0)
  expect_identical(built$manifest$padded_codes, rep(NA_real_, 3))
  drop_padded_codes(parquet_dir)

  # The error for the new table suggests a call that downloads only its ZIP.
  err <- tryCatch(
    record_build(tables = "imunes_isentas", dir = dir),
    error = identity
  )
  expect_s3_class(err, "error")
  hints <- hinted_downloads(err)
  expect_length(hints, 1)
  server$downloads <- server$downloads[0, ]
  for (hint in hints) {
    run_hint(hint, dir)
  }
  expect_identical(server$downloads$file, imunes_archive)

  built <- record_build(
    tables = c("regime_tributario", "imunes_isentas"),
    dir = dir
  )
  expect_match(built$messages, "Skipping 3 files", all = FALSE)
  converted <- grep("Converting", built$messages, value = TRUE)
  expect_length(converted, 1)
  expect_match(converted, imunes_archive, fixed = TRUE)
  expect_match(padded_message(built$messages), "\\b3 ([A-Za-z]+ )*codes\\b")
  expect_identical(file.mtime(paths), modified)
  expect_identical(unname(tools::md5sum(paths)), original$md5)

  saved <- utils::read.csv(file.path(parquet_dir, "manifest.csv"))
  saved <- saved[order(saved$source_file), ]
  expect_identical(saved$source_file, c(imunes_archive, names(ecf_archives)))
  expect_equal(saved$padded_codes, c(3, NA, NA, NA))
  expect_identical(collect_table("regime_tributario", dir = dir), regime)
  expect_equal(
    collect_table("imunes_isentas", dir = dir),
    expected_imunes_rows()
  )
})

# Duplicated keys in paths with glob characters ------------------------------

# Creates `dir` with a downloaded month that has two ZIPs of `cnaes` and two of
# `motivos`, with three codes each. `cnaes` and `motivos` give the number of
# codes that the two ZIPs of the table share. Every other code is in one ZIP
# only, but all directories have the same codes. The files are written in a plain
# folder and then copied.
write_downloads <- function(dir, cnaes = 0, motivos = 0) {
  plain <- local_month_dir(
    extra = c(cnaes = "Cnaes1.zip", motivos = "Motivos1.zip")
  )
  shared <- c(Cnaes = cnaes, Motivos = motivos)
  for (name in names(shared)) {
    first <- 1:3
    second <- first + 3 - shared[[name]]
    codes <- list(first, second)
    archives <- paste0(name, c("", "1"), ".zip")
    for (i in 1:2) {
      text <- paste0('"', codes[[i]], '";"Texto"\n', collapse = "")
      replace_month_archive(plain, archives[[i]], text)
    }
  }
  dir.create(dir, recursive = TRUE)
  stopifnot(file.copy(file.path(plain, "2026-09"), dir, recursive = TRUE))
  return(invisible(dir))
}

# Writes the downloads of two folders next to each other, or of the subfolder
# `child` of both, and builds `cnaes` in the second one. `own` and `other` give
# the number of duplicated keys in each. Returns the path of the first.
local_sibling_downloads <- function(
  name,
  sibling,
  own,
  other,
  child = NULL,
  env = parent.frame()
) {
  root <- withr::local_tempdir(.local_envir = env)
  dirs <- file.path(root, c(name, sibling))
  if (!is.null(child)) {
    dirs <- file.path(dirs, child)
  }
  write_downloads(dirs[[1]], cnaes = own)
  write_downloads(dirs[[2]], cnaes = other)
  record_build("2026-09", tables = "cnaes", dir = dirs[[2]])
  return(dirs[[1]])
}

# The warnings of a build, sorted. A warning about duplicated keys becomes the
# table and the number of keys, such as "cnaes 2". Others stay as they are.
key_warnings <- function(built) {
  pattern <- '^"([a-z_]+)" .*\\b([0-9]+) duplicated key.*$'
  return(sort(sub(pattern, "\\1 \\2", built$warnings), method = "radix"))
}

# Builds `cnaes` in each folder named in `siblings`, whose values are the names
# of the folders next to them. Expects a warning only if the folder itself has
# duplicated keys, with their number.
expect_own_keys <- function(siblings, child = NULL) {
  for (name in names(siblings)) {
    for (own in c(0, 2)) {
      dir <- local_sibling_downloads(
        name,
        siblings[[name]],
        own = own,
        other = if (own == 0) 1 else 0,
        child = child
      )
      built <- record_build("2026-09", tables = "cnaes", dir = dir)
      expected <- if (own == 0) character() else "cnaes 2"
      expect_identical(key_warnings(built), expected, info = paste(name, own))
      expect_equal(built$manifest$rows, c(3, 3), info = name)
    }
  }
}

# Expects a finished build of `tables`, two files each, with a single warning,
# which says that the duplicated keys of these tables were not checked.
expect_unchecked_build <- function(built, dir, tables) {
  expect_length(built$warnings, 1)
  text <- paste(built$warnings, collapse = " ")
  for (table in tables) {
    expect_match(text, table, fixed = TRUE, info = dir)
  }
  expect_match(text, "duplicated keys?\\b", info = dir)
  expect_match(text, "(not|cannot) (be |been )?check", info = dir)
  expect_match(text, "rename|move", ignore.case = TRUE, info = dir)
  # Neither a number of duplicated keys nor a claim that there are none.
  told <- c(built$warnings, built$messages)
  expect_no_match(told, "([0-9]|\\bno) duplicated key", info = dir)

  manifest <- built$manifest
  expect_setequal(manifest$table, tables)
  expect_equal(manifest$rows, rep(3, 2 * length(tables)), info = dir)
  expect_true(all(manifest$table_complete), info = dir)
  saved <- saved_manifest(dir)
  expect_equal(saved[names(manifest)], manifest, info = dir)
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  expect_setequal(
    list.files(parquet_dir, all.files = TRUE, recursive = TRUE),
    c(".lock", "manifest.csv", manifest$parquet_file)
  )
  md5 <- tools::md5sum(file.path(parquet_dir, manifest$parquet_file))
  expect_identical(unname(md5), manifest$md5, info = dir)
}

# The tests with `*`, `?` or `\` in a folder name skip Windows, where these
# characters are not valid in names.

test_that("a build in a normal path warns about the keys of each table", {
  root <- withr::local_tempdir()
  tables <- c("cnaes", "motivos")
  dir <- write_downloads(file.path(root, "d'agua 1"), cnaes = 2)
  built <- record_build("2026-09", tables = tables, dir = dir)
  expect_identical(key_warnings(built), "cnaes 2")
  dir <- write_downloads(file.path(root, "both"), cnaes = 2, motivos = 1)
  built <- record_build("2026-09", tables = tables, dir = dir)
  expect_identical(key_warnings(built), c("cnaes 2", "motivos 1"))
})

test_that("a build does not warn about keys repeated in a sibling folder", {
  skip_on_os("windows")
  for (name in c("v*", "v-ol?")) {
    dir <- local_sibling_downloads(name, "v-old", own = 0, other = 0)
    built <- record_build("2026-09", tables = "cnaes", dir = dir)
    expect_identical(key_warnings(built), character(), info = name)
  }
})

test_that("a build counts its own duplicated keys, not those of a sibling", {
  expect_own_keys(c("data[1]" = "data1"))
  skip_on_os("windows")
  expect_own_keys(c("v*" = "v-old"))
})

test_that("the key check works in a folder that its own pattern does not match", {
  expect_own_keys(c("[ab]" = "a", "[!a]" = "b", "[]a]" = "a"))
})

test_that("the key check works with glob characters in a parent folder", {
  expect_own_keys(c("data[1]" = "data1"), child = "cnpj")
  skip_on_os("windows")
  expect_own_keys(c("v*" = "v-old"), child = "cnpj")
})

test_that("the key check works with a relative `dir`", {
  # In the second case, the glob character is only in the working directory.
  for (child in list(NULL, "cnpj")) {
    for (own in c(0, 2)) {
      other <- if (own == 0) 1 else 0
      dir <- local_sibling_downloads("data[1]", "data1", own, other, child)
      built <- withr::with_dir(
        dirname(dir),
        record_build("2026-09", tables = "cnaes", dir = basename(dir))
      )
      expected <- if (own == 0) character() else "cnaes 2"
      info <- paste(basename(dir), own)
      expect_identical(key_warnings(built), expected, info = info)
    }
  }
})

test_that("a build that skips every file checks only its own keys", {
  for (own in c(0, 2)) {
    other <- if (own == 0) 1 else 0
    dir <- local_sibling_downloads("data[1]", "data1", own, other)
    record_build("2026-09", tables = "cnaes", dir = dir)
    built <- record_build("2026-09", tables = "cnaes", dir = dir)
    expect_match(built$messages, "Skipping 2 files", all = FALSE)
    expected <- if (own == 0) character() else "cnaes 2"
    expect_identical(key_warnings(built), expected, info = paste(own))
  }
})

test_that("a build finishes and warns once if it cannot check the keys", {
  skip_on_os("windows")
  root <- withr::local_tempdir()
  for (name in c("a\\b[1]", "a\\b*", "v?/a\\b")) {
    dir <- write_downloads(file.path(root, name))
    built <- record_build("2026-09", tables = "cnaes", dir = dir)
    expect_unchecked_build(built, dir, "cnaes")
  }
  # The last folder again, with every file already built.
  built <- record_build("2026-09", tables = "cnaes", dir = dir)
  expect_match(built$messages, "Skipping 2 files", all = FALSE)
  expect_unchecked_build(built, dir, "cnaes")
})

test_that("one warning names every table whose keys were not checked", {
  skip_on_os("windows")
  dir <- write_downloads(file.path(withr::local_tempdir(), "a\\b[1]"))
  tables <- c("cnaes", "motivos")
  built <- record_build("2026-09", tables = tables, dir = dir)
  expect_unchecked_build(built, dir, tables)
})

test_that("a build does not hide duplicated keys that it cannot check", {
  skip_on_os("windows")
  dir <- file.path(withr::local_tempdir(), "a\\b[1]")
  write_downloads(dir, cnaes = 2)
  tables <- c("cnaes", "motivos")
  built <- record_build("2026-09", tables = tables, dir = dir)
  expect_unchecked_build(built, dir, tables)
})

test_that("a folder named like a Hive partition does not change the key check", {
  root <- withr::local_tempdir()
  for (own in c(0, 2)) {
    # The files are built before the folder gets its name, so that this covers
    # only the check and not the conversion.
    plain <- write_downloads(file.path(root, "plain"), cnaes = own)
    record_build("2026-09", tables = "cnaes", dir = plain)
    dir <- file.path(root, own, "codigo=9")
    dir.create(dirname(dir))
    stopifnot(file.rename(plain, dir))
    built <- record_build("2026-09", tables = "cnaes", dir = dir)
    expect_match(built$messages, "Skipping 2 files", all = FALSE)
    expected <- if (own == 0) character() else "cnaes 2"
    expect_identical(key_warnings(built), expected, info = paste(own))
  }
})

# Links that match a path with glob characters --------------------------------

# Builds `cnaes` and `estabelecimentos` in a folder called `name`, and again
# after adding `link` next to it, a symbolic link to the same folder. Expects the
# right counts both times. Returns the second build.
expect_same_counts <- function(name, link) {
  root <- withr::local_tempdir()
  dir <- file.path(root, name)
  stopifnot(file.rename(local_month_dir(), dir))
  tables <- c("cnaes", "estabelecimentos")
  expected <- data.frame(
    table = tables,
    rows = 1,
    invalid_dates = c(0, 1),
    nul_bytes = 0,
    duplicate_rows = 0,
    blank_rows = 0,
    padded_codes = 0
  )
  counts <- function(built) {
    rows <- match(tables, built$manifest$table)
    counts <- built$manifest[rows, names(expected)]
    rownames(counts) <- NULL
    return(counts)
  }

  built <- record_build("2026-09", tables = tables, dir = dir)
  expect_equal(counts(built), expected, info = name)
  linked <- file.symlink(dir, file.path(root, link))
  skip_if_not(linked, "the platform cannot create the link")
  built <- record_build("2026-09", tables, dir = dir, overwrite = TRUE)
  expect_equal(counts(built), expected, info = paste(name, link))
  saved <- saved_manifest(dir)
  expect_equal(saved[names(built$manifest)], built$manifest, info = name)
  return(invisible(built))
}

test_that("a link that matches the path does not change the counts", {
  skip_on_os("windows")
  built <- expect_same_counts("v*", "v-link")
  expect_identical(built$warnings, character())
  expect_same_counts("v-?", "v-1")
})

test_that("a build finishes if DuckDB cannot escape the path", {
  skip_on_os("windows")
  # The path also has a backslash, so the keys are not checked.
  built <- expect_same_counts("a\\b*", "a\\b-link")
  expect_match(built$warnings, "not checked")
})

# Folders named like a column -------------------------------------------------

# DuckDB can read a folder named `uf=SP` as the value of the column `uf`. These
# tests read the rows with collect_table(), which ignores folder names.

test_that("a parent folder named like a column does not change its values", {
  plain <- local_month_dir()
  csv <- fixture_text("estabelecimentos.csv")
  csv <- sub(";SP;", ";RJ;", csv, fixed = TRUE, useBytes = TRUE)
  replace_month_archive(plain, "Estabelecimentos0.zip", csv)
  dir <- file.path(withr::local_tempdir(), "uf=SP", "cnpj")
  dir.create(dirname(dir))
  stopifnot(file.rename(plain, dir))

  record_build("2026-09", tables = "estabelecimentos", dir = dir)
  expect_identical(collect_table("estabelecimentos", dir = dir)$uf, "RJ")
})

test_that("a `dir` named like a column does not turn rows into duplicates", {
  plain <- local_month_dir()
  replace_month_archive(plain, "Cnaes.zip", '"1";"A"\n"2";"A"\n"3";"C"\n')
  dir <- file.path(withr::local_tempdir(), "codigo=9")
  stopifnot(file.rename(plain, dir))

  built <- record_build("2026-09", tables = "cnaes", dir = dir)
  expect_identical(built$warnings, character())
  expect_equal(built$manifest$rows, 3)
  expect_equal(built$manifest$duplicate_rows, 0)
  expect_identical(
    collect_table("cnaes", dir = dir),
    data.frame(codigo = c("1", "2", "3"), descricao = c("A", "A", "C"))
  )
})

test_that("a folder named like an integer column does not stop the build", {
  local_ecf_server()
  # The source has years other than 2020, in CSVs with a header.
  dir <- file.path(withr::local_tempdir(), "ano=2020")
  download_ecf(dir)
  manifest <- build_ecf(dir)
  expect_equal(sum(manifest$rows), nrow(expected_ecf_rows()))
  expect_identical(
    collect_table("regime_tributario", dir = dir),
    expected_ecf_rows()
  )
})
