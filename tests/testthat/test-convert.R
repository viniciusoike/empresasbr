test_that("transcoding preserves Latin-1 bytes including C1 controls", {
  input <- tempfile()
  output <- tempfile()
  on.exit(unlink(c(input, output)))
  bytes <- as.raw(c(65, 128:159, 233, 10))
  writeBin(bytes, input)
  cnpj_transcode(input, output, chunk_size = 7L)
  expect_identical(
    utf8ToInt(readChar(output, file.info(output)$size)),
    c(65L, 128:159, 233L, 10L)
  )
})

test_that("transcoding drops NUL bytes and counts them", {
  input <- tempfile()
  output <- tempfile()
  on.exit(unlink(c(input, output)))
  writeBin(as.raw(c(65, 0, 0, 233, 0, 10)), input)
  result <- cnpj_transcode(input, output, chunk_size = 2L)
  expect_identical(readLines(output, encoding = "UTF-8"), "A\u00e9")
  expect_equal(result$bytes, 6)
  expect_equal(result$nul_bytes, 3)
})

test_that("transcoding reads from a connection", {
  input <- tempfile()
  output <- tempfile()
  on.exit(unlink(c(input, output)))
  writeBin(as.raw(c(65, 233, 10)), input)
  cnpj_transcode(file(input), output)
  expect_identical(readLines(output, encoding = "UTF-8"), "A\u00e9")
})

test_that("every fixture converts with the schema and preserves source text", {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  tables <- unique(
    utils::read.csv(system.file("schema.csv", package = "empresasbr"))$table
  )
  for (table in tables) {
    # The converter does not read headers or `,` as delimiter until #26.
    if (table == "regime_tributario") {
      next
    }
    path <- tempfile(fileext = ".parquet")
    result <- cnpj_convert_csv(
      test_path("fixtures", paste0(table, ".csv")),
      path,
      table,
      con
    )
    dat <- DBI::dbGetQuery(
      con,
      paste("SELECT * FROM read_parquet(", DBI::dbQuoteString(con, path), ")")
    )
    schema <- cnpj_schema(table)
    expect_named(dat, schema$column)
    expect_equal(result$rows, nrow(dat))
    expect_equal(
      result$invalid_dates,
      if (table == "estabelecimentos") 1 else 0
    )
    expect_gt(nrow(dat), 0)
    original <- utils::read.csv(
      test_path("fixtures", paste0(table, ".csv")),
      header = FALSE,
      sep = ";",
      colClasses = "character",
      fileEncoding = "latin1",
      na.strings = character(),
      strip.white = FALSE
    )
    names(original) <- schema$column
    for (column in schema$column[schema$type == "VARCHAR"]) {
      expect_type(dat[[column]], "character")
      expect_identical(dat[[column]], original[[column]])
    }
    types <- DBI::dbGetQuery(
      con,
      paste(
        "DESCRIBE SELECT * FROM read_parquet(",
        DBI::dbQuoteString(con, path),
        ")"
      )
    )
    expect_identical(types$column_type, schema$type)
    for (column in schema$column[schema$type == "DATE"]) {
      expect_s3_class(dat[[column]], "Date")
    }
    unlink(path)
  }
})

test_that("conversion fails on extra columns without publishing output", {
  input <- tempfile()
  output <- tempfile(fileext = ".parquet")
  on.exit(unlink(c(input, output)))
  writeLines('"001";"name";"unexpected"', input)
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  expect_error(cnpj_convert_csv(input, output, "cnaes", con))
  expect_identical(file.exists(output), FALSE)
})

read_fixture_parquet <- function(table, con) {
  output <- tempfile(fileext = ".parquet")
  on.exit(unlink(output))
  cnpj_convert_csv(
    test_path("fixtures", paste0(table, ".csv")),
    output,
    table,
    con
  )
  return(DBI::dbGetQuery(
    con,
    paste0("SELECT * FROM read_parquet(", DBI::dbQuoteString(con, output), ")")
  ))
}

test_that("cleaning preserves identifiers and text, and fixes only typed values", {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  empresas <- read_fixture_parquet("empresas", con)
  expect_identical(empresas$cnpj_basico, "00012345")
  expect_identical(empresas$razao_social, 'Razão "Árvore"')
  expect_equal(empresas$capital_social, 1234.56)
  estabelecimentos <- read_fixture_parquet("estabelecimentos", con)
  expect_identical(estabelecimentos$cnpj_ordem, "0001")
  expect_identical(estabelecimentos$cnpj_dv, "09")
  expect_identical(estabelecimentos$cep, "01001000")
  expect_identical(estabelecimentos$nome_fantasia, 'Loja "Matriz"')
  expect_identical(estabelecimentos$nome_cidade_exterior, "")
  for (column in c(
    "data_situacao_cadastral",
    "data_inicio_atividades",
    "data_situacao_especial"
  )) {
    expect_identical(estabelecimentos[[column]], as.Date(NA_character_))
  }
  socios <- read_fixture_parquet("socios", con)
  expect_identical(socios$data_entrada_sociedade, as.Date("2026-01-15"))
  cnaes <- read_fixture_parquet("cnaes", con)
  expect_equal(sum(utf8ToInt(cnaes$descricao) %in% 128:159), 2L)
})

test_that("multiline quoted fields survive streaming conversion", {
  input <- tempfile()
  output <- tempfile(fileext = ".parquet")
  on.exit(unlink(c(input, output)))
  writeBin(charToRaw('"001";"line 1\nline 2"\n'), input)
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  cnpj_convert_csv(input, output, "cnaes", con)
  dat <- DBI::dbGetQuery(
    con,
    paste0("SELECT * FROM read_parquet(", DBI::dbQuoteString(con, output), ")")
  )
  expect_identical(dat$descricao, "line 1\nline 2")
})


test_that("existing Parquet output is preserved", {
  output <- tempfile(fileext = ".parquet")
  on.exit(unlink(output))
  bytes <- charToRaw("existing output")
  writeBin(bytes, output)
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  expect_error(
    cnpj_convert_csv(test_path("fixtures", "cnaes.csv"), output, "cnaes", con),
    "already exists"
  )
  expect_identical(readBin(output, "raw", n = length(bytes)), bytes)
})
