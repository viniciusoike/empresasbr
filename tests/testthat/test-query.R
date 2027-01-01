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
    error <- expect_error(
      suppressMessages(cnpj_connect("2026-09", base_url = published_url))
    )
    # A narrow console may wrap the message.
    text <- gsub("\\s+", " ", conditionMessage(error))
    expect_match(text, "httpfs", info = state)
    expect_match(text, "internet", info = state)
    expect_match(text, "extensions.duckdb.org", fixed = TRUE, info = state)
    # DuckDB's error stays available as the cause.
    cause <- conditionMessage(error$parent)
    expect_identical(cause, httpfs_errors[[state]], info = state)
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

# Glob characters and relative paths -----------------------------------------

path_tables <- c("cnaes", "motivos")

# The codes in the build `label`: two files per table, with one row each. No two
# builds, tables or files share a code.
build_codes <- function(label, tables) {
  return(paste(label, rep(tables, each = 2), 1:2))
}

# Creates `dir` with the build `label`. The files are written in a plain folder
# and then copied, because these tests are about reading, not building.
write_build <- function(
  dir,
  label,
  tables = path_tables,
  period = "2026-09"
) {
  plain <- withr::local_tempdir()
  con <- DBI::dbConnect(suppressMessages(duckdb::duckdb()))
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  manifest <- data.frame(
    month = basename(period),
    table = rep(tables, each = 2),
    parquet_file = paste0(rep(tables, each = 2), "/part-", 1:2, ".parquet")
  )
  utils::write.csv(
    manifest,
    file.path(plain, "manifest.csv"),
    row.names = FALSE
  )
  for (table in tables) {
    dir.create(file.path(plain, table))
  }
  sql <- paste0(
    "COPY (SELECT '",
    build_codes(label, tables),
    "' AS codigo, 'x' AS descricao) TO '",
    file.path(plain, manifest$parquet_file),
    "' (FORMAT parquet)"
  )
  for (statement in sql) {
    DBI::dbExecute(con, statement)
  }
  parquet_dir <- file.path(dir, period, "parquet")
  dir.create(parquet_dir, recursive = TRUE)
  copied <- file.copy(
    list.files(plain, full.names = TRUE),
    parquet_dir,
    recursive = TRUE
  )
  stopifnot(copied)
  return(invisible(dir))
}

# Writes the build "own" in the folder `name` and the build "sibling" in the
# folder `sibling` next to it, or in the subfolder `child` of both. Returns the
# path of "own".
local_siblings <- function(
  name,
  sibling,
  child = NULL,
  env = parent.frame()
) {
  root <- withr::local_tempdir(.local_envir = env)
  dirs <- file.path(root, c(name, sibling))
  if (!is.null(child)) {
    dirs <- file.path(dirs, child)
  }
  write_build(dirs[[1]], "own")
  write_build(dirs[[2]], "sibling")
  return(dirs[[1]])
}

# Opens a build with cnpj_tbl() and with cnpj_connect(). Returns a function that
# reads the codes of `table` from the first and of every table from the second.
open_build <- function(dir = NULL, table = "cnaes", env = parent.frame()) {
  query <- cnpj_tbl(table, dir = dir)
  withr::defer(
    DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE),
    envir = env
  )
  con <- cnpj_connect(dir = dir)
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE), envir = env)
  return(function() {
    codes <- lapply(DBI::dbListTables(con), function(name) {
      return(dplyr::pull(dplyr::tbl(con, name), "codigo"))
    })
    return(list(
      cnpj_tbl = sort(dplyr::pull(query, "codigo"), method = "radix"),
      cnpj_connect = sort(unlist(codes), method = "radix")
    ))
  })
}

# What that function returns if both read only the build `label`.
opened_codes <- function(label, table = "cnaes", tables = path_tables) {
  return(list(
    cnpj_tbl = build_codes(label, table),
    cnpj_connect = sort(build_codes(label, tables), method = "radix")
  ))
}

# Expects queries to read the folders named in `siblings`, whose values are the
# names of the folders next to them.
expect_own_codes <- function(siblings, child = NULL) {
  for (name in names(siblings)) {
    dir <- local_siblings(name, siblings[[name]], child)
    read <- open_build(dir)
    expect_identical(read(), opened_codes("own"), info = name)
  }
}

# On Windows, a link to a folder is a junction, because unlink() cannot delete
# symbolic links to folders there.
local_link <- function(target, link) {
  is_junction <- .Platform$OS.type == "windows" && dir.exists(target)
  make_link <- if (is_junction) Sys.junction else file.symlink
  linked <- suppressWarnings(make_link(target, link))
  skip_if_not(linked && file.exists(link), "symbolic links are not supported")
  return(invisible(link))
}

# Points `link` to another target.
replace_link <- function(target, link) {
  unlink(link, recursive = TRUE)
  stopifnot(!file.exists(link))
  return(local_link(target, link))
}

# Both ways to open a build, as functions that also disconnect.
path_queries <- list(
  cnpj_tbl = function(...) collect_table("cnaes", ...),
  cnpj_connect = function(...) {
    con <- cnpj_connect(...)
    return(describe_connection(con))
  }
)

# The tests with `*`, `?` or `\` in a folder name skip Windows, where these
# characters are not valid in names.

test_that("brackets in `dir` do not select a sibling folder", {
  expect_own_codes(c(
    "data[1]" = "data1",
    "[ab]" = "a",
    "[!a]" = "b",
    "[]a]" = "a"
  ))
})

test_that("wildcards in `dir` do not select a sibling folder", {
  skip_on_os("windows")
  expect_own_codes(c(
    "v*" = "v-old",
    "q?" = "q1",
    "**" = "other",
    "[*]" = "*",
    "v*[1]?" = "v-old1a"
  ))
})

test_that("glob characters in a parent folder do not select another one", {
  expect_own_codes(c("data[1]" = "data1"), child = "cnpj")
  skip_on_os("windows")
  expect_own_codes(c("v*" = "v-old", "q?" = "q1"), child = "cnpj")
})

test_that("glob characters in the cache option do not select a sibling", {
  dir <- local_siblings("data[1]", "data1")
  withr::local_options(empresasbr.cache_dir = dir)
  read <- open_build()
  expect_identical(read(), opened_codes("own"))
})

test_that("glob characters do not select the ECF snapshot of a sibling", {
  dir <- local_siblings("data[1]", "data1")
  ecf <- "regime_tributario"
  write_build(dir, "own", ecf, "ecf/2026-12")
  sibling <- file.path(dirname(dir), "data1")
  write_build(sibling, "sibling", ecf, "ecf/2026-12")
  read <- open_build(dir, table = ecf)
  expect_identical(read(), opened_codes("own", ecf, c(path_tables, ecf)))
})

test_that("cnpj_estabelecimentos_full() reads only the selected folder", {
  tables <- setdiff(all_tables, c("simples", "socios"))
  plain <- local_month_dir()
  record_build("2026-09", tables = tables, dir = plain)
  drop_sources(file.path(plain, "2026-09"))
  root <- withr::local_tempdir()
  for (name in c("data[1]", "data1")) {
    dir.create(file.path(root, name))
    file.copy(
      file.path(plain, "2026-09"),
      file.path(root, name),
      recursive = TRUE
    )
  }
  # The sibling has the same tables, but no establishments of the fixture.
  con <- DBI::dbConnect(suppressMessages(duckdb::duckdb()))
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  file <- saved_manifest(plain)
  file <- file$parquet_file[file$table == "estabelecimentos"]
  path <- file.path("2026-09", "parquet", file)
  DBI::dbExecute(
    con,
    paste0(
      "COPY (SELECT * REPLACE ('99999999' AS cnpj_basico) FROM read_parquet('",
      file.path(plain, path),
      "')) TO '",
      file.path(root, "data1", path),
      "' (FORMAT parquet)"
    )
  )

  expected <- utils::read.csv(
    test_path("fixtures", "estabelecimentos.csv"),
    sep = ";",
    header = FALSE,
    colClasses = "character",
    fileEncoding = "latin1"
  )
  withr::local_dir(root)
  query <- cnpj_estabelecimentos_full(dir = "data[1]")
  withr::defer(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  # The second read is from a directory without a build.
  for (folder in c(root, withr::local_tempdir())) {
    withr::local_dir(folder)
    expect_setequal(dplyr::pull(query, "cnpj_basico"), expected[[1]])
  }
})

# Opens relative paths in the folder `start`, as `dir` and as the cache option.
# Then changes the working directory to `folder` and expects to read the same
# build. The folder `other` has builds with the same relative paths, and `empty`
# has none.
expect_same_build_in <- function(folder) {
  root <- withr::local_tempdir()
  write_build(file.path(root, "start", "cache"), "start")
  write_build(file.path(root, "start", "data[1]"), "start")
  write_build(file.path(root, "start", "data1"), "sibling")
  write_build(file.path(root, "other", "cache"), "other")
  write_build(file.path(root, "other", "data[1]"), "other")
  dir.create(file.path(root, "empty"))
  withr::local_dir(file.path(root, "start"))
  read <- lapply(
    c("cache", "./cache", "../start/cache", "data[1]"),
    open_build,
    env = environment()
  )
  withr::local_options(empresasbr.cache_dir = "cache")
  read <- c(read, open_build())
  withr::local_dir(file.path(root, folder))
  for (read_codes in read) {
    expect_identical(read_codes(), opened_codes("start"))
  }
}

test_that("an open query ignores a build in the new working directory", {
  expect_same_build_in("other")
})

test_that("an open query works from a directory without a build", {
  expect_same_build_in("empty")
})

test_that("a relative `dir` works in a folder with glob characters", {
  dir <- local_siblings("data[1]", "data1", child = "cnpj")
  withr::local_dir(dirname(dir))
  read <- open_build("cnpj")
  expect_identical(read(), opened_codes("own"))
})

test_that("`dir` can be a symbolic link or hold one", {
  dir <- local_siblings("data[1]", "data1")
  root <- dirname(dir)
  # To a folder with glob characters, and with glob characters in the link.
  local_link(dir, file.path(root, "link"))
  write_build(file.path(root, "plain"), "plain")
  local_link(file.path(root, "plain"), file.path(root, "link[1]"))
  write_build(file.path(root, "link1"), "sibling")
  # To the folder of a month.
  dir.create(file.path(root, "months"))
  local_link(
    file.path(dir, "2026-09"),
    file.path(root, "months", "2026-09")
  )
  labels <- c("link" = "own", "link[1]" = "plain", "months" = "own")
  for (name in names(labels)) {
    read <- open_build(file.path(root, name))
    expect_identical(read(), opened_codes(labels[[name]]), info = name)
  }
})

test_that("an open query keeps the folder that a link pointed to", {
  root <- withr::local_tempdir()
  write_build(file.path(root, "first"), "first")
  write_build(file.path(root, "second"), "second")
  link <- local_link(file.path(root, "first"), file.path(root, "link"))
  read <- open_build(link)
  replace_link(file.path(root, "second"), link)
  expect_identical(read(), opened_codes("first"))
})

# Replaces `path`, inside the Parquet folder of a build, with a link to another
# build. Then changes the link, and expects an open query to keep reading `codes`
# from the table `cnaes`.
expect_first_target <- function(path, codes) {
  root <- withr::local_tempdir()
  for (name in c("first", "second", "cache")) {
    write_build(file.path(root, name), name)
  }
  target <- function(name) file.path(root, name, "2026-09", "parquet", path)
  link <- target("cache")
  replace_link(target("first"), link)
  read <- open_build(file.path(root, "cache"))
  expected <- list(
    cnpj_tbl = codes,
    cnpj_connect = c(build_codes("cache", "motivos"), codes)
  )
  expected$cnpj_connect <- sort(expected$cnpj_connect, method = "radix")
  expect_identical(read(), expected)
  replace_link(target("second"), link)
  expect_identical(read(), expected)
}

test_that("an open query keeps the target of a link to a table folder", {
  expect_first_target("cnaes", build_codes("first", "cnaes"))
})

test_that("an open query keeps the target of a link to a Parquet file", {
  # unlink() cannot delete symbolic links on Windows, and junctions are only for
  # folders.
  skip_on_os("windows")
  expect_first_target(
    "cnaes/part-1.parquet",
    c("cache cnaes 2", "first cnaes 1")
  )
})

test_that("`~` in `dir` is the home folder", {
  home <- dirname(local_siblings("data[1]", "data1"))
  write_build(file.path(home, "cache"), "home")
  withr::local_envvar(HOME = home)
  skip_if_not(identical(path.expand("~"), home), "`~` does not follow HOME")
  read <- open_build("~/cache")
  expect_identical(read(), opened_codes("home"))
  read <- open_build("~/data[1]")
  expect_identical(read(), opened_codes("own"))
})

test_that("spaces, accents, apostrophes and other characters work", {
  names <- c(
    "with space",
    "S\u00e3o Jos\u00e9",
    "d'agua",
    "a]b {c} 100% #1 ~x",
    "Caixa d'\u00e1gua 'S\u00e3o Jo\u00e3o'"
  )
  expect_own_codes(stats::setNames(rep("other", length(names)), names))
  expect_own_codes(stats::setNames(paste0(names, "1"), paste0(names, "[1]")))
})

# Expects to read the folder `disk` with the name `given`, where the file system
# treats both as the same.
expect_same_folder <- function(disk, given, sibling) {
  dir <- local_siblings(disk, sibling)
  given <- file.path(dirname(dir), given)
  skip_if_not(dir.exists(given), "the file system tells the names apart")
  read <- open_build(given)
  expect_identical(read(), opened_codes("own"), info = given)
}

test_that("`dir` can differ from the name on disk in case", {
  expect_same_folder("Data", "data", "other")
  expect_same_folder("Data[1]", "data[1]", "data1")
})

test_that("`dir` can differ from the name on disk in Unicode form", {
  expect_same_folder("S\u00e3o", "Sa\u0303o", "other")
  expect_same_folder("S\u00e3o[1]", "Sa\u0303o[1]", "Sa\u0303o1")
})

test_that("a glob character and a backslash in a local path stop a query", {
  skip_on_os("windows")
  withr::local_options(cli.condition_width = Inf)
  root <- withr::local_tempdir()
  withr::local_dir(root)
  for (dir in c("a\\b[1]", "a\\b*", "a\\b?", "a\\b/data[1]", "v*/a\\b")) {
    write_build(dir, "own")
    for (query in path_queries) {
      text <- tryCatch(
        {
          query(dir = dir)
          "The query did not stop."
        },
        error = conditionMessage
      )
      expect_match(text, "rename|move", ignore.case = TRUE)
      expect_match(text, dir, fixed = TRUE)
      # The path is shown as given, so without the working directory.
      expect_no_match(text, basename(root), fixed = TRUE)
    }
  }
})

# DuckDB finds an escaped path only in folders that it can list. If it finds
# none, it reads the folder with the escaped name.
test_that("a glob character in a folder that cannot be listed stops a query", {
  skip_on_os("windows")
  withr::local_options(cli.condition_width = Inf)
  dir <- local_siblings("data[1]", "data[[]1]")
  parent <- dirname(dir)
  Sys.chmod(parent, "111")
  withr::defer(Sys.chmod(parent, "755"))
  skip_if(file.access(parent, 4) == 0, "the user can list every folder")
  for (query in path_queries) {
    err <- expect_error(query(dir = dir), "rename|move", ignore.case = TRUE)
    expect_match(conditionMessage(err), dir, fixed = TRUE)
  }
})

test_that("a backslash without a glob character works", {
  skip_on_os("windows")
  expect_own_codes(c("a\\b" = "ab"))
})

test_that("messages show `dir` as given", {
  withr::local_options(cli.condition_width = Inf)
  withr::local_dir(dirname(local_siblings("data[1]", "data1")))
  dir.create("empty[1]")
  write_build("missing[1]", "own")
  unlink("missing[1]/2026-09/parquet/cnaes", recursive = TRUE, expand = FALSE)
  for (query in path_queries) {
    expect_error(query(dir = "empty[1]"), "'empty[1]'", fixed = TRUE)
    expect_error(
      query(month = "2026-08", dir = "data[1]"),
      "'data[1]/2026-08/parquet'",
      fixed = TRUE
    )
    expect_error(
      query(dir = "missing[1]"),
      "'missing[1]/2026-09/parquet'",
      fixed = TRUE
    )
  }
})

test_that("a folder named like a Hive partition adds no column", {
  dir <- local_siblings("ano=2026", "other", child = "cache")
  withr::local_dir(dirname(dir))
  # Both the relative path and the absolute path of the same folder.
  for (path in c("cache", dir)) {
    codes <- collect_table("cnaes", dir = path)
    expect_named(codes, c("codigo", "descricao"), info = path)
  }
})

test_that("remote URLs reach DuckDB unchanged", {
  root <- withr::local_tempdir()
  name <- "data[1]%20~b"
  write_build(file.path(root, name), "own")
  published <- local_published_build(root)
  base_url <- paste0(published_url, "/", name)
  codes <- collect_table("cnaes", month = "2026-09", base_url = base_url)$codigo
  expect_identical(codes, build_codes("own", "cnaes"))
  parquet <- paste0(
    base_url,
    "/2026-09/parquet/",
    rep(path_tables, each = 2),
    "/part-",
    1:2,
    ".parquet"
  )
  expect_identical(
    published("urls"),
    c(paste0(base_url, "/2026-09/parquet/manifest.csv"), parquet)
  )
  views <- paste(published("statements"), collapse = "\n")
  for (url in parquet) {
    expect_match(views, paste0("'", url, "'"), fixed = TRUE)
  }
})

# DuckDB's folder ---------------------------------------------------------------

# An interactive session in an empty home folder, where duckdb asks to create
# `~/.duckdb`. Returns a function that gives the number of questions so far.
local_empty_home <- function(env = parent.frame()) {
  home <- withr::local_tempdir(.local_envir = env)
  asked <- 0L
  withr::local_envvar(
    HOME = home,
    USERPROFILE = home,
    DUCKDB_R_HOME = NA,
    .local_envir = env
  )
  withr::local_options(
    rlang_interactive = TRUE,
    duckdb.home = NULL,
    askYesNo = function(...) {
      asked <<- asked + 1L
      return(TRUE)
    },
    .local_envir = env
  )
  return(list(path = home, asked = function() asked))
}

extension_folder <- function(con) {
  return(
    DBI::dbGetQuery(
      con,
      "SELECT current_setting('extension_directory') AS path"
    )$path
  )
}

test_that("queries and builds do not ask to create a folder for DuckDB", {
  dir <- local_month_dir()
  home <- local_empty_home()
  suppressMessages(cnpj_build("2026-09", tables = all_tables, dir = dir))
  queries <- list(
    cnpj_tbl = function() dbplyr::remote_con(cnpj_tbl("empresas", dir = dir)),
    cnpj_connect = function() cnpj_connect(dir = dir),
    cnpj_estabelecimentos_full = function() {
      return(dbplyr::remote_con(cnpj_estabelecimentos_full(dir = dir)))
    },
    cnpj_duplicates = function() {
      return(dbplyr::remote_con(cnpj_duplicates("empresas", dir = dir)))
    }
  )
  for (name in names(queries)) {
    con <- queries[[name]]()
    folder <- extension_folder(con)
    DBI::dbDisconnect(con, shutdown = TRUE)
    expect_identical(home$asked(), 0L, info = name)
    # duckdb keeps extensions here if the user declines the folder.
    expect_identical(
      normalizePath(folder, "/", mustWork = FALSE),
      normalizePath(
        file.path(tempdir(), "duckdb", "extensions"),
        "/",
        mustWork = FALSE
      ),
      info = name
    )
  }
  expect_false(dir.exists(file.path(home$path, ".duckdb")))
})

test_that("queries use the folder that the user chose for DuckDB", {
  dir <- local_cnaes_month()
  home <- local_empty_home()
  folder <- function() {
    con <- cnpj_connect(dir = dir)
    withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
    return(basename(dirname(extension_folder(con))))
  }
  dir.create(file.path(home$path, ".duckdb"))
  expect_identical(folder(), ".duckdb")
  withr::local_envvar(DUCKDB_R_HOME = file.path(home$path, "from-variable"))
  expect_identical(folder(), "from-variable")
  withr::local_options(duckdb.home = file.path(home$path, "from-option"))
  expect_identical(folder(), "from-option")
  expect_identical(home$asked(), 0L)
})

test_that("the httpfs message says if the download is temporary", {
  dir <- local_cnaes_month()
  home <- local_empty_home()
  download_message <- function() {
    local_published_build(dir, httpfs = "missing")
    message <- capture_messages(
      con <- cnpj_connect("2026-09", base_url = published_url)
    )
    DBI::dbDisconnect(con, shutdown = TRUE)
    expect_length(message, 1)
    return(gsub("\\s+", " ", message))
  }
  message <- download_message()
  expect_match(message, "temporary")
  expect_match(message, "cnpj_connect", fixed = TRUE)
  dir.create(file.path(home$path, ".duckdb"))
  expect_no_match(download_message(), "temporary")
  expect_identical(home$asked(), 0L)
})
