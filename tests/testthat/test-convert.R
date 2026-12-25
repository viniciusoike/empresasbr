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
  # The CSVs of the ECF tables have a header and come several to a ZIP, so
  # test-build.R covers those tables through cnpj_build().
  for (table in all_tables) {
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
    # Conversion does not keep the row order. The first column is the key in
    # every fixture with more than one row.
    dat <- dat[order(dat[[1]]), ]
    original <- original[order(original[[1]]), ]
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

test_that("the zipped Simples fixture converts with its values intact", {
  zip <- local_simples_zip()
  output <- withr::local_tempfile(fileext = ".parquet")
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  result <- cnpj_convert_csv(
    unz(zip, cnpj_zip_entry(zip)),
    output,
    "simples",
    con
  )
  expect_equal(result$rows, 8)
  expect_equal(result$invalid_dates, 0)
  expect_equal(result$duplicate_rows, 0)
  expect_equal(result$blank_rows, 0)

  simples <- DBI::dbGetQuery(
    con,
    paste0(
      "SELECT * FROM read_parquet(",
      DBI::dbQuoteString(con, output),
      ") ORDER BY cnpj_basico"
    )
  )
  expect_identical(
    simples$cnpj_basico,
    c("00000000", "00012345", paste0("9999000", 1:6))
  )
  expect_identical(
    simples$opcao_simples,
    c("N", "S", "S", "S", "N", "S", "N", "N")
  )
  expect_identical(
    simples$opcao_mei,
    c("N", "N", "S", "N", "N", "N", "S", "S")
  )
  # 00000000 is a missing date. Dates after the file date (2026-11-14) and
  # exclusions one day before the option are valid.
  expect_equal(
    simples$data_opcao_simples,
    as.Date(c(
      NA,
      "2018-01-01",
      "2020-01-15",
      "2027-01-01",
      "2024-06-10",
      "2023-06-01",
      "2019-01-01",
      NA
    ))
  )
  expect_equal(
    simples$data_exclusao_simples,
    as.Date(c(NA, NA, "2026-12-31", NA, "2024-06-09", NA, "2020-12-31", NA))
  )
  expect_equal(
    simples$data_opcao_mei,
    as.Date(c(
      NA,
      NA,
      "2020-02-03",
      NA,
      NA,
      "2024-03-11",
      "2021-01-05",
      "2022-08-01"
    ))
  )
  expect_equal(
    simples$data_exclusao_mei,
    as.Date(c(NA, NA, "2026-11-30", NA, NA, "2024-03-10", NA, NA))
  )
})

test_that("Simples rows are duplicates when they share cnpj_basico", {
  input <- withr::local_tempfile(
    lines = c(
      # A complete row and a blank row for the same company.
      '"99990001";"S";"20200115";"00000000";"N";"00000000";"00000000"',
      '"99990001";"";"00000000";"00000000";"";"00000000";"00000000"',
      # Two rows that conflict.
      '"99990002";"S";"20200115";"00000000";"N";"00000000";"00000000"',
      '"99990002";"N";"20200115";"20201231";"N";"00000000";"00000000"'
    )
  )
  output <- withr::local_tempfile(fileext = ".parquet")
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  result <- cnpj_convert_csv(input, output, "simples", con)
  expect_equal(result$blank_rows, 1)
  simples <- DBI::dbGetQuery(
    con,
    paste0(
      "SELECT * FROM read_parquet(",
      DBI::dbQuoteString(con, output),
      ") ORDER BY cnpj_basico, opcao_simples"
    )
  )
  expect_identical(simples$cnpj_basico, c("99990001", "99990002", "99990002"))
  expect_identical(simples$opcao_simples, c("S", "N", "S"))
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

# Line endings ---------------------------------------------------------------

line_breaks <- c(LF = "\n", CRLF = "\r\n", CR = "\r")

# The bytes of a cnaes CSV in Latin-1. `text` holds the descriptions, named by
# code. Each record ends with `eol`, except the last one, which ends with
# `final`.
cnaes_csv <- function(text, eol, final = eol) {
  fields <- gsub('"', '""', text, fixed = TRUE)
  records <- paste0('"', names(text), '";"', fields, '"')
  csv <- paste0(paste(records, collapse = eol), final)
  return(charToRaw(iconv(enc2utf8(csv), from = "UTF-8", to = "latin1")))
}

# Converts the bytes of a cnaes CSV. Returns the metrics and the rows of the
# Parquet file, ordered by code because the conversion does not keep the order.
convert_cnaes <- function(csv) {
  dir <- withr::local_tempdir()
  input <- file.path(dir, "cnaes.csv")
  output <- file.path(dir, "cnaes.parquet")
  writeBin(csv, input)
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  metrics <- cnpj_convert_csv(input, output, "cnaes", con)
  dat <- DBI::dbGetQuery(
    con,
    paste0(
      "SELECT * FROM read_parquet(",
      DBI::dbQuoteString(con, output),
      ") ORDER BY codigo"
    )
  )
  return(list(metrics = metrics, data = dat))
}

# Expects the Parquet file to hold each distinct record of `text` once, with
# its exact description, and the metrics to describe the source CSV.
expect_cnaes <- function(text, eol, final = eol) {
  csv <- cnaes_csv(text, eol, final)
  converted <- convert_cnaes(csv)
  records <- data.frame(codigo = names(text), descricao = unname(text))
  expected <- unique(records)
  expect_identical(converted$data$codigo, expected$codigo)
  expect_identical(converted$data$descricao, expected$descricao)
  metrics <- converted$metrics
  expect_equal(metrics$rows, nrow(expected))
  expect_equal(metrics$duplicate_rows, nrow(records) - nrow(expected))
  expect_equal(metrics$csv_bytes, length(csv))
  expect_equal(metrics$nul_bytes, 0)
  return(invisible(converted))
}

for (eol in c("LF", "CRLF")) {
  end <- line_breaks[[eol]]

  test_that(paste("a CSV with", eol, "line endings converts"), {
    text <- c("1" = "Caf\u00e9", "2" = "Bar")
    expect_cnaes(text, end)
    expect_cnaes(text, end, final = "")
    expect_cnaes(text[1], end)
  })

  for (inner in names(line_breaks)) {
    broken <- paste0("Caf\u00e9", line_breaks[[inner]], "Bar")
    case <- paste(inner, "in a field of a CSV with", eol, "line endings")

    test_that(paste(case, "is kept in the first record"), {
      expect_cnaes(c("1" = broken, "2" = "C", "3" = "D"), end)
    })

    test_that(paste(case, "is kept in a later record"), {
      expect_cnaes(c("1" = "A", "2" = broken, "3" = "D"), end)
    })

    test_that(paste(case, "is kept in the only record"), {
      expect_cnaes(c("1" = broken), end)
    })

    test_that(paste(case, "is kept without a final line ending"), {
      expect_cnaes(c("1" = broken, "2" = "C"), end, final = "")
    })

    test_that(paste(case, "is kept next to escaped quotes"), {
      break_text <- line_breaks[[inner]]
      expect_cnaes(
        c(
          "1" = paste0('"A"', break_text, '"B"'),
          "2" = paste0(break_text, '"'),
          "3" = ""
        ),
        end
      )
    })
  }
}

test_that("a single record without a line ending keeps the breaks in its field", {
  for (inner in line_breaks) {
    expect_cnaes(c("1" = paste0("A", inner, "B")), eol = "", final = "")
  }
  expect_cnaes(c("1" = "A\nB\r\nC\rD"), eol = "", final = "")
  expect_cnaes(c("1" = "A"), eol = "", final = "")
})

test_that("a CSV with CR line endings converts", {
  expect_cnaes(c("1" = "A", "2" = "B", "3" = "C"), "\r")
  expect_cnaes(c("1" = "A", "2" = "B"), "\r", final = "")
  expect_cnaes(c("1" = "A"), "\r")
})

test_that("duplicates of a first record with another line break are counted", {
  expect_cnaes(c("1" = "A\r\nB", "1" = "A\r\nB", "2" = "C", "2" = "C"), "\n")
})

test_that("NUL bytes next to a line break are dropped and counted", {
  nul <- as.raw(0)
  csv <- c(
    charToRaw('"1";"A\r'),
    nul,
    charToRaw('\nB"'),
    nul,
    charToRaw('\n"2";"C"\n')
  )
  converted <- convert_cnaes(csv)
  expect_identical(converted$data$codigo, c("1", "2"))
  expect_identical(converted$data$descricao, c("A\r\nB", "C"))
  expect_equal(converted$metrics$rows, 2)
  expect_equal(converted$metrics$duplicate_rows, 0)
  expect_equal(converted$metrics$csv_bytes, length(csv))
  expect_equal(converted$metrics$nul_bytes, 2)
})

test_that("an empty CSV converts to zero rows", {
  converted <- convert_cnaes(raw())
  expect_named(converted$data, c("codigo", "descricao"))
  expect_equal(nrow(converted$data), 0)
  expect_equal(converted$metrics$rows, 0)
  expect_equal(converted$metrics$duplicate_rows, 0)
  expect_equal(converted$metrics$csv_bytes, 0)
  expect_equal(converted$metrics$nul_bytes, 0)
})

test_that("a CSV that mixes line endings between records fails", {
  mixed <- c(
    '"1";"A"\n"2";"B"\r\n"3";"C"\n',
    '"1";"A"\r\n"2";"B"\n"3";"C"\r\n',
    '"1";"A"\n"2";"B"\r"3";"C"\n',
    # The break in the first field is the ending of the second record.
    '"1";"A\r\nX"\n"2";"B"\r\n"3";"C"\n',
    '"1";"A\nX"\r\n"2";"B"\n"3";"C"\r\n'
  )
  for (csv in mixed) {
    expect_error(
      convert_cnaes(charToRaw(csv)),
      "CSV Error",
      info = encodeString(csv)
    )
  }
})

# A chunk of one byte ends at every position of the file, such as between the
# CR and the LF of a line ending or between two escaped quotes.
for (size in c(1L, 2L, 3L, 7L)) {
  test_that(paste("line endings survive in chunks of size", size), {
    transcode <- cnpj_transcode
    local_mocked_bindings(
      cnpj_transcode = function(...) transcode(..., chunk_size = size)
    )
    # These also convert when the first line break in the file is taken as the
    # line ending.
    expect_cnaes(c("1" = "A", "2" = "B"), "\r\n")
    expect_cnaes(c("1" = "A", "2" = "B"), "\r")
    expect_cnaes(c("1" = "A"), "\r")
    expect_cnaes(c("1" = "A\r\nB"), eol = "", final = "")
    # These do not.
    expect_cnaes(c("1" = '"A"\r\n"B"', "2" = "C"), "\n")
    expect_cnaes(c("1" = "A\rB", "2" = "C"), "\n")
    expect_cnaes(c("1" = '"A"\n"B"', "2" = "C"), "\r\n")
    expect_cnaes(c("1" = "A\rB", "2" = "C"), "\r\n")
  })
}

# The conversion reads 1 MB at a time. Each first record below has a CR as the
# last byte of the first chunk, and stays under DuckDB's limit of 2 MB a line.
chunk_bytes <- 1024L * 1024L
long_records <- list(
  "a CRLF line ending" = list(before = "A\nB", after = "", eol = "\r\n"),
  "a CRLF in a field" = list(before = "A", after = "\r\nB", eol = "\n"),
  "a lone CR in a field" = list(before = "A", after = "\rB", eol = "\n")
)
for (case in names(long_records)) {
  test_that(paste("a chunk may end at the CR of", case), {
    record <- long_records[[case]]
    # The bytes of `"1";"`, of the CR and, before a line ending, of the quote
    # that closes the field.
    other <- 5L + nchar(record$before) + if (record$after == "") 2L else 1L
    text <- paste0(
      record$before,
      strrep("x", chunk_bytes - other),
      record$after
    )
    text <- c("1" = text, "2" = "C")
    csv <- cnaes_csv(text, record$eol)
    expect_identical(csv[chunk_bytes], charToRaw("\r"))
    expect_cnaes(text, record$eol)
  })
}
