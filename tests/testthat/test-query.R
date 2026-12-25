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

# ECF snapshots --------------------------------------------------------------

test_that("cnpj_tbl() reads the newest or an explicit ECF snapshot", {
  dir <- local_two_snapshots()
  dir.create(file.path(dir, "ecf", "2027-01"))
  collect_ecf <- function(...) {
    query <- cnpj_tbl("regime_tributario", dir = dir, ...)
    on.exit(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
    expect_s3_class(query, "tbl_sql")
    return(sort_ecf(dplyr::collect(query)))
  }
  expect_identical(collect_ecf(), expected_ecf_rows())
  expect_identical(collect_ecf(month = "2026-12"), expected_ecf_rows())
  old <- collect_ecf(month = "2026-10")
  expect_equal(nrow(old), 15)
  expect_true("99.000.099/0001-00" %in% old$cnpj)
  expect_false("29.000.009/0001-00" %in% old$cnpj)
})

test_that("cnpj_tbl() needs only the Parquet files of a snapshot", {
  dir <- local_two_snapshots()
  snapshot_dir <- file.path(dir, "ecf", "2026-12")
  unlink(file.path(snapshot_dir, c(names(ecf_archives), "files.csv")))
  query <- cnpj_tbl("regime_tributario", dir = dir)
  withr::defer(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  expect_equal(nrow(dplyr::collect(query)), 23L)
})

test_that("cnpj_tbl() stops for an ECF snapshot that was not built", {
  empty <- withr::local_tempdir()
  # A month folder is not a snapshot.
  dir <- local_month_dir()
  suppressMessages(cnpj_build("2026-09", tables = "cnaes", dir = dir))
  two <- local_two_snapshots()
  cases <- list(
    list(dir = empty, month = "latest"),
    list(dir = dir, month = "latest"),
    list(dir = dir, month = "2026-09"),
    list(dir = two, month = "2026-08")
  )
  # So that a valid call works in every case.
  local_ecf_server()
  for (case in cases) {
    err <- tryCatch(
      cnpj_tbl("regime_tributario", month = case$month, dir = case$dir),
      error = identity
    )
    expect_s3_class(err, "error")
    expect_no_match(conditionMessage(err), "must contain CNPJ table names")
    if (case$month != "latest") {
      expect_match(conditionMessage(err), case$month, fixed = TRUE)
    }
    for (hint in hinted_downloads(err)) {
      expect_identical(
        unique(run_hint(hint, withr::local_tempdir())$month),
        "2026-12"
      )
    }
  }
})

test_that("cnpj_tbl() reads a published ECF snapshot", {
  dir <- local_two_snapshots()
  urls <- local_published_build(dir)
  # A trailing slash in `base_url` is ignored.
  for (base_url in c(published_url, paste0(published_url, "/"))) {
    query <- cnpj_tbl(
      "regime_tributario",
      month = "2026-12",
      base_url = base_url
    )
    result <- sort_ecf(dplyr::collect(query))
    DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE)
    expect_identical(result, expected_ecf_rows())
  }
  tree <- paste0(published_url, "/ecf/2026-12/parquet/")
  expect_setequal(
    urls(),
    paste0(
      tree,
      c(
        "manifest.csv",
        "regime_tributario/entidades-lucro-arbitrado.parquet",
        "regime_tributario/entidades-lucro-presumido.parquet",
        "regime_tributario/entidades-lucro-real.parquet"
      )
    )
  )
})

test_that("a published ECF snapshot must be named", {
  dir <- local_two_snapshots()
  urls <- local_published_build(dir)
  expect_error(
    cnpj_tbl("regime_tributario", base_url = published_url),
    "YYYY-MM"
  )
  expect_length(urls(), 0)
})

# A directory with the 2026-09 month and the two ECF snapshots, all built.
local_month_and_snapshots <- function(env = parent.frame()) {
  dir <- local_month_dir(env = env)
  suppressMessages(
    cnpj_build("2026-09", tables = c("empresas", "cnaes"), dir = dir)
  )
  file.copy(file.path(local_two_snapshots(), "ecf"), dir, recursive = TRUE)
  return(dir)
}

# The tables on a connection and the number of tax regime rows.
describe_connection <- function(con) {
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  tables <- sort(DBI::dbListTables(con))
  rows <- 0
  if ("regime_tributario" %in% tables) {
    rows <- DBI::dbGetQuery(
      con,
      "SELECT count(*) AS n FROM regime_tributario"
    )$n
  }
  return(list(tables = tables, rows = rows))
}

test_that("cnpj_connect() joins companies to their tax regime", {
  dir <- local_month_and_snapshots()
  con <- cnpj_connect("2026-09", dir = dir)
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  regimes <- dplyr::tbl(con, "regime_tributario") |>
    dplyr::mutate(
      cnpj_basico = dplyr::sql(
        "substr(regexp_replace(cnpj, '[^0-9]', '', 'g'), 1, 8)"
      )
    )
  result <- dplyr::tbl(con, "empresas") |>
    dplyr::inner_join(regimes, by = "cnpj_basico") |>
    dplyr::collect()
  expect_identical(result$cnpj_basico, "00012345")
  expect_identical(result$razao_social, "Raz\u00e3o \"\u00c1rvore\"")
  expect_identical(result$cnpj, "00.012.345/0001-09")
  expect_identical(result$ano, 2023L)
  expect_identical(result$forma_de_tributacao, "LUCRO PRESUMIDO")
})

test_that("cnpj_connect() opens the ECF snapshot named in `ecf`", {
  expect_identical(
    names(formals(cnpj_connect)),
    c(
      "month",
      "dir",
      "base_url",
      "ecf"
    )
  )
  expect_null(formals(cnpj_connect)$ecf)

  dir <- local_month_and_snapshots()
  both <- c("cnaes", "empresas", "regime_tributario")
  newest <- list(tables = both, rows = 23)
  expect_equal(describe_connection(cnpj_connect(dir = dir)), newest)
  expect_equal(
    describe_connection(cnpj_connect("2026-09", dir = dir, ecf = "latest")),
    newest
  )
  expect_equal(
    describe_connection(cnpj_connect(dir = dir, ecf = "2026-12")),
    newest
  )
  expect_equal(
    describe_connection(cnpj_connect(dir = dir, ecf = "2026-10")),
    list(tables = both, rows = 15)
  )
  expect_error(cnpj_connect(dir = dir, ecf = "2026-11"), "2026-11")
  for (ecf in list("2026-9", c("2026-10", "2026-12"), NA_character_, 202612)) {
    expect_error(cnpj_connect(dir = dir, ecf = ecf), "ecf")
  }
})

test_that("cnpj_connect() opens a month without an ECF snapshot", {
  dir <- local_month_dir()
  suppressMessages(cnpj_build("2026-09", tables = "cnaes", dir = dir))
  month_only <- list(tables = "cnaes", rows = 0)
  expect_equal(describe_connection(cnpj_connect(dir = dir)), month_only)
  expect_error(cnpj_connect(dir = dir, ecf = "latest"), "ECF|ecf")
  expect_error(cnpj_connect(dir = dir, ecf = "2026-12"), "2026-12")

  # A snapshot that was downloaded but not built cannot be opened.
  local_ecf_server()
  download_ecf(dir)
  expect_equal(describe_connection(cnpj_connect(dir = dir)), month_only)
  expect_error(cnpj_connect(dir = dir, ecf = "latest"), "ECF|ecf")
})

test_that("cnpj_connect() opens a published ECF snapshot only when named", {
  dir <- local_month_and_snapshots()
  urls <- local_published_build(dir)
  expect_equal(
    describe_connection(cnpj_connect("2026-09", base_url = published_url)),
    list(tables = c("cnaes", "empresas"), rows = 0)
  )
  expect_false(any(grepl("/ecf/", urls(), fixed = TRUE)))
  expect_error(
    cnpj_connect("2026-09", base_url = published_url, ecf = "latest"),
    "YYYY-MM"
  )
  expect_false(any(grepl("/ecf/", urls(), fixed = TRUE)))

  expect_equal(
    describe_connection(
      cnpj_connect("2026-09", base_url = published_url, ecf = "2026-10")
    ),
    list(tables = c("cnaes", "empresas", "regime_tributario"), rows = 15)
  )
  expect_true(
    paste0(published_url, "/ecf/2026-10/parquet/manifest.csv") %in% urls()
  )
  expect_false(any(grepl("2026-12", urls(), fixed = TRUE)))
  expect_error(
    cnpj_connect("2026-09", base_url = published_url, ecf = "2026-08"),
    "ecf/2026-08"
  )
})

test_that("a manifest with tables of the other source is invalid", {
  dir <- local_month_and_snapshots()
  # Adds a row for `table` to a manifest, with a Parquet file that exists.
  add_table <- function(folder, table) {
    parquet_dir <- file.path(dir, folder, "parquet")
    path <- file.path(parquet_dir, "manifest.csv")
    manifest <- utils::read.csv(path)
    row <- manifest[1, ]
    row$table <- table
    row$parquet_file <- paste0(table, "/", table, ".parquet")
    dir.create(file.path(parquet_dir, table))
    file.copy(
      file.path(parquet_dir, manifest$parquet_file[[1]]),
      file.path(parquet_dir, row$parquet_file)
    )
    utils::write.csv(rbind(manifest, row), path, row.names = FALSE)
  }

  add_table("ecf/2026-12", "motivos")
  expect_error(cnpj_tbl("regime_tributario", dir = dir), "invalid")
  expect_error(cnpj_connect(dir = dir, ecf = "2026-12"), "invalid")
  # The other snapshot and the month are intact.
  expect_equal(
    describe_connection(cnpj_connect(dir = dir, ecf = "2026-10"))$rows,
    15
  )

  add_table("2026-09", "regime_tributario")
  expect_error(cnpj_tbl("cnaes", dir = dir), "invalid")
  expect_error(cnpj_connect(dir = dir, ecf = "2026-10"), "invalid")

  local_published_build(dir)
  expect_error(
    cnpj_tbl("cnaes", month = "2026-09", base_url = published_url),
    "invalid"
  )
  expect_error(
    cnpj_tbl(
      "regime_tributario",
      month = "2026-12",
      base_url = published_url
    ),
    "invalid"
  )
})

# A directory with the 2026-09 month and an ECF snapshot with `tables`.
local_month_and_ecf <- function(tables, env = parent.frame()) {
  dir <- local_month_dir(env = env)
  record_build("2026-09", tables = "empresas", dir = dir)
  local_ecf_server()
  download_ecf(dir, tables = tables)
  record_build(tables = tables, dir = dir)
  return(dir)
}

test_that("a snapshot can hold one ECF table or both", {
  tables <- c("imunes_isentas", "regime_tributario")
  expected <- list(
    imunes_isentas = expected_imunes_rows(),
    regime_tributario = expected_ecf_rows()
  )
  for (built in list(tables[1], tables[2], tables)) {
    info <- paste(built, collapse = " and ")
    dir <- local_month_and_ecf(built)
    for (ecf in list(NULL, "latest", "2026-12")) {
      con <- cnpj_connect("2026-09", dir = dir, ecf = ecf)
      expect_setequal(DBI::dbListTables(con), c("empresas", built))
      for (table in built) {
        rows <- sort_ecf(dplyr::collect(dplyr::tbl(con, table)))
        expect_equal(rows, expected[[table]], info = info)
      }
      DBI::dbDisconnect(con, shutdown = TRUE)
    }
    for (table in built) {
      expect_equal(
        collect_table(table, month = "2026-12", dir = dir),
        expected[[table]],
        info = info
      )
    }
    for (table in setdiff(tables, built)) {
      expect_error(
        cnpj_tbl(table, dir = dir),
        paste0(table, ".*not in the manifest")
      )
    }
  }
})

test_that("companies join to their immune or exempt returns", {
  dir <- local_month_and_ecf("imunes_isentas")
  con <- cnpj_connect(dir = dir)
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  returns <- dplyr::tbl(con, "imunes_isentas") |>
    dplyr::select(!"razao_social") |>
    dplyr::mutate(
      cnpj_basico = dplyr::sql(
        "substr(regexp_replace(cnpj, '[^0-9]', '', 'g'), 1, 8)"
      )
    )
  result <- dplyr::tbl(con, "empresas") |>
    dplyr::inner_join(returns, by = "cnpj_basico") |>
    dplyr::collect()
  expect_identical(result$cnpj_basico, "00012345")
  expect_identical(result$cnpj, "00.012.345/0001-09")
  expect_equal(result$dt_ini, as.Date("2023-01-01"))
  expect_equal(result$dt_fin, as.Date("2023-12-31"))
  expect_identical(result$forma_trib, "ISENTO DO IRPJ")
})

test_that("cnpj_tbl() reads the published table of immune and exempt entities", {
  dir <- local_month_and_ecf("imunes_isentas")
  # A manifest without padded_codes, as in earlier builds, is valid too.
  for (legacy in c(FALSE, TRUE)) {
    if (legacy) {
      drop_padded_codes(file.path(dir, "ecf", "2026-12", "parquet"))
    }
    urls <- local_published_build(dir)
    rows <- collect_table(
      "imunes_isentas",
      month = "2026-12",
      base_url = published_url
    )
    expect_equal(rows, expected_imunes_rows())
    expect_setequal(
      urls(),
      paste0(
        published_url,
        "/ecf/2026-12/parquet/",
        c(
          "manifest.csv",
          "imunes_isentas/entidades-imunes-e-isentas.parquet"
        )
      )
    )
  }
})

# Interrupted builds ---------------------------------------------------------

test_that("queries stop at a table whose build did not finish", {
  dir <- local_incomplete_month()
  older <- local_month_dir("2026-08")
  record_build("2026-08", tables = "empresas", dir = older)
  file.copy(file.path(older, "2026-08"), dir, recursive = TRUE)
  # The check needs only the Parquet files and their manifest.
  drop_sources(file.path(dir, "2026-09"))

  for (month in c("latest", "2026-09")) {
    for (query in list(cnpj_tbl, cnpj_duplicates)) {
      expect_incomplete(
        query("empresas", month = month, dir = dir),
        "empresas",
        "2026-09"
      )
    }
  }
  # The complete table of the same build and the older month can be read.
  expect_no_warning(cnaes <- collect_table("cnaes", dir = dir))
  expect_equal(nrow(cnaes), 1)
  older <- collect_table("empresas", month = "2026-08", dir = dir)
  expect_equal(nrow(older), 1)
})

test_that("the suggested build calls finish the build", {
  dir <- local_month_and_snapshots()
  for (period in c("2026-09", "ecf/2026-12")) {
    manifest <- saved_manifest(dir, period)
    manifest$table_complete <- FALSE
    path <- file.path(dir, period, "parquet", "manifest.csv")
    utils::write.csv(manifest, path, row.names = FALSE)
  }

  # A narrow console wraps the message, and the calls must survive that.
  withr::local_options(cli.condition_width = 60)
  err <- expect_error(cnpj_connect(dir = dir), "complete")
  text <- conditionMessage(err)
  expect_match(text, "with\\s+the\\s+same\\s+`dir`")
  calls <- regmatches(text, gregexpr("cnpj_build\\([^`]+\\)", text))[[1]]
  # The month and the ECF snapshot need separate calls.
  expect_length(calls, 2)
  for (call in calls) {
    call <- str2lang(call)
    call$dir <- dir
    suppressMessages(suppressWarnings(eval(call)))
  }
  expect_no_warning(con <- cnpj_connect(dir = dir))
  expect_setequal(
    describe_connection(con)$tables,
    c("cnaes", "empresas", "regime_tributario")
  )
})

test_that("one row marked incomplete is enough to stop a query", {
  dir <- local_month_dir(extra = c(empresas = "Empresas1.zip"))
  record_build("2026-09", tables = c("empresas", "cnaes"), dir = dir)
  manifest <- saved_manifest(dir)
  manifest$table_complete <- manifest$source_file != "Empresas1.zip"
  utils::write.csv(
    manifest,
    file.path(dir, "2026-09", "parquet", "manifest.csv"),
    row.names = FALSE
  )
  expect_incomplete(cnpj_tbl("empresas", dir = dir), "empresas", "2026-09")
  expect_warning(con <- cnpj_connect(dir = dir), "empresas")
  expect_identical(describe_connection(con)$tables, "cnaes")
})

test_that("cnpj_tbl() ignores an incomplete table that the query does not use", {
  # The connection of cnpj_tbl() also holds lookup tables, such as cnaes.
  dir <- local_incomplete_month(c(cnaes = "Cnaes2.zip"))
  expect_no_warning(empresas <- collect_table("empresas", dir = dir))
  expect_equal(nrow(empresas), 1)
  expect_incomplete(cnpj_tbl("cnaes", dir = dir), "cnaes", "2026-09")
})

test_that("a missing file of an incomplete table does not block other tables", {
  dir <- local_incomplete_month()
  unlink(file.path(dir, "2026-09", "parquet", "empresas"), recursive = TRUE)
  expect_equal(nrow(collect_table("cnaes", dir = dir)), 1)
  expect_warning(con <- cnpj_connect(dir = dir), "empresas")
  expect_identical(describe_connection(con)$tables, "cnaes")
  expect_incomplete(cnpj_tbl("empresas", dir = dir), "empresas", "2026-09")

  # A missing file of a complete table still stops the query.
  unlink(file.path(dir, "2026-09", "parquet", "cnaes"), recursive = TRUE)
  expect_error(cnpj_tbl("cnaes", dir = dir), "missing files")
})

test_that("cnpj_connect() leaves incomplete tables out with a warning", {
  dir <- local_incomplete_month()
  drop_sources(file.path(dir, "2026-09"))
  for (month in c("latest", "2026-09")) {
    expect_warning(con <- cnpj_connect(month, dir = dir), "empresas")
    expect_identical(describe_connection(con)$tables, "cnaes")
  }

  dir <- local_incomplete_month(tables = "empresas")
  local_published_build(dir)
  no_table <- "No\\s+table\\s+is\\s+complete"
  expect_error(cnpj_connect(dir = dir), no_table)
  expect_error(cnpj_connect("2026-09", base_url = published_url), no_table)
})

test_that("an incomplete published build is reported", {
  dir <- local_incomplete_month()
  local_published_build(dir)
  for (query in list(cnpj_tbl, cnpj_duplicates)) {
    expect_incomplete(
      query("empresas", month = "2026-09", base_url = published_url),
      "empresas",
      "2026-09",
      published = TRUE
    )
  }
  expect_no_warning(
    cnaes <- collect_table("cnaes", month = "2026-09", base_url = published_url)
  )
  expect_equal(nrow(cnaes), 1)
  expect_warning(
    con <- cnpj_connect("2026-09", base_url = published_url),
    "empresas"
  )
  expect_identical(describe_connection(con)$tables, "cnaes")
})

test_that("an incomplete ECF snapshot follows the same rules", {
  dir <- local_month_and_snapshots()
  snapshot_dir <- file.path(dir, "ecf", "2026-12")
  # Lucro Real is the last file of the snapshot.
  break_archive(file.path(snapshot_dir, "entidades-lucro-real.zip"))
  fail_build(tables = "regime_tributario", dir = dir, overwrite = TRUE)
  drop_sources(snapshot_dir)
  local_published_build(dir)
  month_tables <- c("cnaes", "empresas")

  for (query in list(cnpj_tbl, cnpj_duplicates)) {
    for (month in c("latest", "2026-12")) {
      expect_incomplete(
        query("regime_tributario", month = month, dir = dir),
        "regime_tributario",
        "2026-12"
      )
    }
    expect_incomplete(
      query("regime_tributario", month = "2026-12", base_url = published_url),
      "regime_tributario",
      "2026-12",
      published = TRUE
    )
  }

  for (ecf in list(NULL, "latest", "2026-12")) {
    expect_warning(
      con <- cnpj_connect(dir = dir, ecf = ecf),
      "regime_tributario"
    )
    expect_identical(describe_connection(con)$tables, month_tables)
  }
  expect_warning(
    con <- cnpj_connect("2026-09", base_url = published_url, ecf = "2026-12"),
    "regime_tributario"
  )
  expect_identical(describe_connection(con)$tables, month_tables)

  # The older snapshot is complete.
  expect_no_warning(con <- cnpj_connect(dir = dir, ecf = "2026-10"))
  expect_equal(describe_connection(con)$rows, 15)
})

# The httpfs extension -------------------------------------------------------

# A build with one table, so a connection creates one view.
local_cnaes_month <- function(env = parent.frame()) {
  dir <- local_month_dir(env = env)
  record_build("2026-09", tables = "cnaes", dir = dir)
  return(dir)
}

# The statements sent to DuckDB, without the definition of the views.
sent_statements <- function(published) {
  return(sub("^CREATE VIEW.*", "CREATE VIEW", published("statements")))
}

test_that("a remote query loads an installed httpfs without a message", {
  dir <- local_cnaes_month()
  published <- local_published_build(dir)
  expect_no_message(
    cnaes <- collect_table("cnaes", month = "2026-09", base_url = published_url)
  )
  expect_identical(cnaes$codigo, "0000001")
  expect_identical(sent_statements(published), c("LOAD httpfs", "CREATE VIEW"))
})

test_that("remote queries install a missing httpfs before the first view", {
  dir <- local_cnaes_month()
  read_connection <- function(...) {
    con <- cnpj_connect(...)
    withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
    return(dplyr::collect(dplyr::tbl(con, "cnaes")))
  }
  read_table <- function(...) collect_table("cnaes", ...)

  for (read in list(read_table, read_connection)) {
    published <- local_published_build(dir, httpfs = "missing")
    messages <- capture_messages(
      cnaes <- read(month = "2026-09", base_url = published_url)
    )
    expect_length(messages, 1)
    expect_match(paste(messages, collapse = ""), "httpfs")
    expect_identical(cnaes$codigo, "0000001")
    expect_identical(
      sent_statements(published),
      c("LOAD httpfs", "INSTALL httpfs", "LOAD httpfs", "CREATE VIEW")
    )
  }
})

test_that("a remote query stops if httpfs cannot be installed or loaded", {
  dir <- local_cnaes_month()
  sent <- list(
    install_fails = c("LOAD httpfs", "INSTALL httpfs"),
    load_fails = c("LOAD httpfs", "INSTALL httpfs", "LOAD httpfs")
  )
  for (state in names(sent)) {
    published <- local_published_build(dir, httpfs = state)
    # The message of an rlang error includes the message of its parent.
    text <- tryCatch(
      {
        suppressMessages(cnpj_connect("2026-09", base_url = published_url))
        "no error"
      },
      error = conditionMessage
    )
    # A narrow console may wrap the message.
    text <- gsub("\\s+", " ", text)
    expect_match(text, "httpfs", info = state)
    expect_match(text, "internet", info = state)
    expect_match(text, "extensions.duckdb.org", fixed = TRUE, info = state)
    expect_match(text, httpfs_errors[[state]], fixed = TRUE, info = state)
    expect_identical(sent_statements(published), sent[[state]], info = state)
    open <- vapply(published("connections"), DBI::dbIsValid, logical(1))
    expect_false(any(open), info = state)
  }
})

test_that("local queries neither install nor load httpfs", {
  dir <- local_cnaes_month()
  published <- local_published_build(dir, httpfs = "missing")
  expect_no_message(cnaes <- collect_table("cnaes", dir = dir))
  expect_identical(cnaes$codigo, "0000001")
  expect_no_message(con <- cnpj_connect(dir = dir))
  expect_identical(describe_connection(con)$tables, "cnaes")
  expect_identical(sent_statements(published), c("CREATE VIEW", "CREATE VIEW"))
})
