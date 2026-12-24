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
      "parquet_file",
      "parquet_bytes",
      "rows",
      "invalid_dates",
      "nul_bytes",
      "duplicate_rows",
      "blank_rows",
      "md5"
    )
  )
  expect_equal(manifest$duplicate_rows, rep(0, 10))
  expect_equal(manifest$blank_rows, rep(0, 10))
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
    list.files(parquet_dir, all.files = TRUE, no.. = TRUE),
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
      parquet_file = "simples/simples.parquet",
      parquet_bytes = file.size(path),
      rows = 8,
      invalid_dates = 0,
      nul_bytes = 0,
      duplicate_rows = 0,
      blank_rows = 0,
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
