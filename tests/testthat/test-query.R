test_that("local connection exposes only manifest-listed Parquet as lazy tables", {
  dir <- local_month_dir()
  suppressMessages(cnpj_build(
    "2026-09",
    tables = "estabelecimentos",
    dir = dir
  ))
  month_dir <- file.path(dir, "2026-09")
  unlink(list.files(month_dir, pattern = "[.]zip$", full.names = TRUE))
  unlink(file.path(month_dir, "files.csv"))

  con <- cnpj_connect(dir = dir)
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  expect_true(DBI::dbExistsTable(con, "estabelecimentos"))
  expect_false(DBI::dbExistsTable(con, "empresas"))
  query <- dplyr::tbl(con, "estabelecimentos") |>
    dplyr::filter(.data$uf == "SP", .data$cnae_fiscal == "0000000") |>
    dplyr::select(dplyr::all_of(c("cnpj_basico", "situacao_cadastral")))
  expect_s3_class(query, "tbl_sql")
  result <- dplyr::collect(query)
  expect_identical(result$cnpj_basico, "00012345")
  expect_identical(result$situacao_cadastral, "02")
})

test_that("cnpj_tbl() provides a lazy local query without source ZIPs", {
  dir <- local_month_dir()
  suppressMessages(cnpj_build("2026-09", tables = "cnaes", dir = dir))
  unlink(list.files(
    file.path(dir, "2026-09"),
    pattern = "[.]zip$",
    full.names = TRUE
  ))
  unlink(file.path(dir, "2026-09", "files.csv"))
  dir.create(file.path(dir, "2026-10"))

  query <- cnpj_tbl("cnaes", dir = dir)
  on.exit(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  expect_s3_class(query, "tbl_sql")
  expect_identical(dplyr::collect(query)$codigo, "0000001")
  expect_error(cnpj_tbl("empresas", dir = dir), "not in the manifest")
})

test_that("cnpj_tbl() returns the Simples values with their types", {
  dir <- local_month_dir()
  suppressMessages(cnpj_build("2026-09", tables = "simples", dir = dir))
  query <- cnpj_tbl("simples", dir = dir)
  on.exit(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  expect_s3_class(query, "tbl_sql")
  result <- as.data.frame(dplyr::collect(query))
  result <- result[order(result$cnpj_basico), ]
  rownames(result) <- NULL

  expected <- utils::read.csv(
    test_path("fixtures", "simples.csv"),
    sep = ";",
    header = FALSE,
    col.names = cnpj_schema("simples")$column,
    colClasses = "character"
  )
  for (column in grep("^data_", names(expected), value = TRUE)) {
    dates <- expected[[column]]
    dates[dates == "00000000"] <- NA
    expected[[column]] <- as.Date(dates, format = "%Y%m%d")
  }
  expect_equal(result, expected)
  expect_type(result$cnpj_basico, "character")
  # Exclusion in the future for a company still in Simples.
  row <- result[result$cnpj_basico == "99990001", ]
  expect_identical(row$opcao_simples, "S")
  expect_equal(row$data_exclusao_simples, as.Date("2026-12-31"))
})

test_that("simples joins to empresas on one connection", {
  dir <- local_month_dir()
  suppressMessages(cnpj_build(
    "2026-09",
    tables = c("empresas", "simples"),
    dir = dir
  ))
  con <- cnpj_connect("2026-09", dir = dir)
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  result <- dplyr::tbl(con, "empresas") |>
    dplyr::inner_join(dplyr::tbl(con, "simples"), by = "cnpj_basico") |>
    dplyr::collect()
  expect_identical(result$cnpj_basico, "00012345")
  expect_identical(result$razao_social, "Razão \"Árvore\"")
  expect_identical(result$opcao_simples, "S")
  expect_equal(result$data_opcao_simples, as.Date("2018-01-01"))
})

test_that("cnpj_tbl() stops when the month was built without Simples", {
  dir <- local_month_dir()
  suppressMessages(cnpj_build("2026-09", tables = "cnaes", dir = dir))
  expect_error(
    cnpj_tbl("simples", dir = dir),
    "simples.*not in the manifest"
  )
})

test_that("cnpj_tbl() rejects an unknown table before reading the manifest", {
  requests <- 0L
  local_mocked_bindings(cnpj_read_remote_manifest = function(url) {
    requests <<- requests + 1L
    stop("The manifest was requested.")
  })
  expect_error(
    cnpj_tbl(
      "clientes",
      month = "2026-09",
      base_url = "https://example.org/data"
    ),
    "must contain CNPJ table names"
  )
  expect_identical(requests, 0L)
})

test_that("manifest paths, rather than directory globs, determine query inputs", {
  dir <- local_month_dir()
  manifest <- suppressMessages(cnpj_build(
    "2026-09",
    tables = "cnaes",
    dir = dir
  ))
  parquet_dir <- file.path(dir, "2026-09", "parquet")
  file.copy(
    file.path(parquet_dir, manifest$parquet_file),
    file.path(parquet_dir, "cnaes", "unlisted.parquet")
  )
  query <- cnpj_tbl("cnaes", month = "2026-09", dir = dir)
  on.exit(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  expect_equal(nrow(dplyr::collect(query)), 1L)
})

test_that("remote URLs use an explicit month and the remote manifest", {
  manifest <- data.frame(
    month = "2026-09",
    table = "cnaes",
    parquet_file = "cnaes/cnaes.parquet"
  )
  url <- NULL
  local_mocked_bindings(cnpj_read_remote_manifest = function(path) {
    url <<- path
    return(manifest)
  })
  files <- cnpj_query_files("2026-09", base_url = "https://example.org/data/")
  expect_identical(url, "https://example.org/data/2026-09/parquet/manifest.csv")
  expect_identical(
    files$path,
    "https://example.org/data/2026-09/parquet/cnaes/cnaes.parquet"
  )
  expect_error(
    cnpj_query_files("latest", base_url = "https://example.org/data"),
    "explicit month"
  )
})

test_that("query validation rejects missing builds and unsafe manifests", {
  dir <- withr::local_tempdir()
  expect_error(cnpj_connect(dir = dir), "built month")
  expect_error(cnpj_tbl("unknown", dir = dir), "table")
  expect_error(cnpj_tbl("clientes", dir = dir), "must contain CNPJ table names")
  expect_error(cnpj_connect(month = "2026-09", dir = dir), "manifest")
  expect_error(
    cnpj_connect(base_url = "ftp://example.org", month = "2026-09"),
    "HTTP"
  )
  expect_error(
    cnpj_connect(base_url = "https://example.org?token=x", month = "2026-09"),
    "HTTP"
  )

  month_dir <- file.path(dir, "2026-09", "parquet")
  dir.create(month_dir, recursive = TRUE)
  utils::write.csv(
    data.frame(
      month = "2026-09",
      table = "cnaes",
      parquet_file = "../secret.parquet"
    ),
    file.path(month_dir, "manifest.csv"),
    row.names = FALSE
  )
  expect_error(cnpj_connect(month = "2026-09", dir = dir), "unsafe")
})
