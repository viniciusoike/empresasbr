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
  manifest <- suppressMessages(cnpj_build("2026-09", dir = dir))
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
      "md5"
    )
  )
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
  expect_equal(manifest$rows, rep(1, 9))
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

test_that("cnpj_build() reports rows and validation results", {
  dir <- local_month_dir()
  expect_snapshot(
    invisible(cnpj_build("2026-09", dir = dir)),
    transform = hide_dir(dir)
  )
})

test_that("cnpj_build() skips built files unless overwrite is TRUE", {
  dir <- local_month_dir()
  suppressMessages(cnpj_build("2026-09", tables = "cnaes", dir = dir))
  path <- file.path(dir, "2026-09", "parquet", "cnaes", "cnaes.parquet")
  writeBin(charToRaw("marker"), path)
  manifest <- suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir)
  )
  expect_identical(readBin(path, "raw", 6), charToRaw("marker"))
  expect_identical(manifest$table, "cnaes")

  manifest <- suppressMessages(
    cnpj_build("2026-09", tables = "cnaes", dir = dir, overwrite = TRUE)
  )
  expect_identical(read_parquet(path)$codigo, "0000001")
  expect_identical(manifest$md5, unname(tools::md5sum(path)))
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
    cnpj_build("2026-08", dir = dir),
    transform = hide_dir(dir)
  )
  unlink(file.path(dir, "2026-09", "Paises.zip"))
  con <- file(file.path(dir, "2026-09", "Cnaes.zip"), "ab")
  writeBin(raw(1), con)
  close(con)
  expect_snapshot(error = TRUE, cnpj_build("2026-09", dir = dir))
  expect_false(dir.exists(file.path(dir, "2026-09", "parquet")))
})

test_that("cnpj_build() validates its arguments", {
  dir <- local_month_dir()
  expect_snapshot(error = TRUE, cnpj_build("2026-9", dir = dir))
  expect_snapshot(error = TRUE, cnpj_build(tables = "simples", dir = dir))
  empty <- withr::local_tempdir()
  expect_snapshot(
    error = TRUE,
    cnpj_build(dir = empty),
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
