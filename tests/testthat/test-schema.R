test_that("RFB schemas cover all nine source tables in source order", {
  tables <- c(
    empresas = 7L,
    estabelecimentos = 30L,
    socios = 11L,
    cnaes = 2L,
    motivos = 2L,
    municipios = 2L,
    naturezas = 2L,
    paises = 2L,
    qualificacoes = 2L
  )

  for (table in names(tables)) {
    schema <- empresasbr:::cnpj_schema(table)
    expect_named(schema, c("column", "type", "cleaning"))
    expect_equal(nrow(schema), unname(tables[[table]]), info = table)
    expect_equal(length(unique(schema$column)), nrow(schema), info = table)
    expect_equal(nzchar(schema$column), rep(TRUE, nrow(schema)), info = table)
    expect_equal(
      schema$column[1],
      if (table %in% c("empresas", "estabelecimentos", "socios")) {
        "cnpj_basico"
      } else {
        "codigo"
      }
    )
    expect_equal(
      length(readLines(
        test_path("fixtures", paste0(table, ".csv")),
        warn = FALSE
      )),
      1L,
      info = table
    )
  }
})

test_that("identifiers, dates, and capital have faithful types and cleaning", {
  empresas <- empresasbr:::cnpj_schema("empresas")
  estabelecimentos <- empresasbr:::cnpj_schema("estabelecimentos")
  socios <- empresasbr:::cnpj_schema("socios")

  expect_equal(
    empresas$column,
    c(
      "cnpj_basico",
      "razao_social",
      "natureza_juridica",
      "qualificacao_responsavel",
      "capital_social",
      "porte_empresa",
      "ente_federativo_responsavel"
    )
  )
  expect_equal(
    empresas$type[empresas$column == "capital_social"],
    "DECIMAL(18,2)"
  )
  expect_equal(
    empresas$cleaning[empresas$column == "capital_social"],
    "decimal_comma"
  )
  expect_equal(
    estabelecimentos$column[1:3],
    c("cnpj_basico", "cnpj_ordem", "cnpj_dv")
  )
  expect_equal(
    estabelecimentos$column,
    c(
      "cnpj_basico",
      "cnpj_ordem",
      "cnpj_dv",
      "matriz_filial",
      "nome_fantasia",
      "situacao_cadastral",
      "data_situacao_cadastral",
      "motivo_situacao_cadastral",
      "nome_cidade_exterior",
      "pais",
      "data_inicio_atividades",
      "cnae_fiscal",
      "cnae_fiscal_secundaria",
      "tipo_logradouro",
      "logradouro",
      "numero",
      "complemento",
      "bairro",
      "cep",
      "uf",
      "municipio",
      "ddd1",
      "telefone1",
      "ddd2",
      "telefone2",
      "ddd_fax",
      "fax",
      "correio_eletronico",
      "situacao_especial",
      "data_situacao_especial"
    )
  )
  expect_equal(
    socios$column,
    c(
      "cnpj_basico",
      "identificador_de_socio",
      "nome_socio",
      "cnpj_cpf_socio",
      "qualificacao_socio",
      "data_entrada_sociedade",
      "pais",
      "representante_legal",
      "nome_representante",
      "qualificacao_representante_legal",
      "faixa_etaria"
    )
  )

  for (schema in list(empresas, estabelecimentos, socios)) {
    expect_equal(
      schema$type[grepl(
        "^(cnpj|cep|codigo|cnae|ddd|telefone|fax)",
        schema$column
      )],
      rep(
        "VARCHAR",
        sum(grepl("^(cnpj|cep|codigo|cnae|ddd|telefone|fax)", schema$column))
      )
    )
    expect_equal(
      schema$cleaning[schema$type == "DATE"],
      rep("invalid_date_to_null", sum(schema$type == "DATE"))
    )
  }
})

test_that("the Simples schema follows the source layout", {
  schema <- cnpj_schema("simples")
  expect_identical(
    schema$column,
    c(
      "cnpj_basico",
      "opcao_simples",
      "data_opcao_simples",
      "data_exclusao_simples",
      "opcao_mei",
      "data_opcao_mei",
      "data_exclusao_mei"
    )
  )
  expect_identical(
    schema$type,
    c("VARCHAR", "VARCHAR", "DATE", "DATE", "VARCHAR", "DATE", "DATE")
  )
  date <- "invalid_date_to_null"
  expect_identical(
    schema$cleaning,
    c("none", "none", date, date, "none", date, date)
  )
})

test_that("the key of simples is cnpj_basico", {
  expect_identical(cnpj_keys[["simples"]], "cnpj_basico")
})

test_that("source fixtures retain problematic bytes and fields", {
  for (table in c(
    "empresas",
    "estabelecimentos",
    "socios",
    "cnaes",
    "motivos",
    "municipios",
    "naturezas",
    "paises",
    "qualificacoes"
  )) {
    path <- test_path("fixtures", paste0(table, ".csv"))
    fields <- utils::read.csv(
      path,
      header = FALSE,
      sep = ";",
      colClasses = "character",
      fileEncoding = "latin1",
      na.strings = character()
    )
    expect_equal(
      ncol(fields),
      nrow(empresasbr:::cnpj_schema(table)),
      info = table
    )
  }

  empresas <- utils::read.csv(
    test_path("fixtures", "empresas.csv"),
    header = FALSE,
    sep = ";",
    colClasses = "character",
    fileEncoding = "latin1"
  )
  estabelecimentos <- utils::read.csv(
    test_path("fixtures", "estabelecimentos.csv"),
    header = FALSE,
    sep = ";",
    colClasses = "character",
    fileEncoding = "latin1"
  )
  expect_equal(empresas[[1]], "00012345")
  expect_equal(empresas[[5]], "1234,56")
  expect_equal(estabelecimentos[[2]], "0001")
  expect_equal(estabelecimentos[[5]], 'Loja "Matriz"')
  expect_equal(estabelecimentos[[7]], "0")
  expect_equal(estabelecimentos[[11]], "20260230")
  expect_equal(estabelecimentos[[30]], "00000000")

  path <- test_path("fixtures", "cnaes.csv")
  bytes <- readBin(path, what = "raw", n = file.info(path)$size)
  expect_equal(any(as.integer(bytes) %in% 128:159), TRUE)
})

test_that("the zipped Simples fixture has the source's bytes and layout", {
  zip <- local_simples_zip()
  entries <- utils::unzip(zip, list = TRUE)
  expect_identical(entries$Name, "F.K03200$W.SIMPLES.CSV.D61114")

  con <- unz(zip, entries$Name, open = "rb")
  bytes <- readBin(con, "raw", n = entries$Length)
  close(con)
  expect_length(bytes, entries$Length)
  # Printable ASCII and LF only, so no NUL, CR or accented byte.
  expect_in(as.integer(bytes), c(10L, 32:126))

  text <- rawToChar(bytes)
  expect_match(text, "\n$")
  rows <- strsplit(text, "\n", fixed = TRUE)[[1]]
  expect_length(rows, 8L)
  # Seven quoted fields per row. The first row is data, not a header.
  flag <- '"[SN]"'
  date <- '"[0-9]{8}"'
  fields <- c('"[0-9]{8}"', flag, date, date, flag, date, date)
  expect_match(rows, paste0("^", paste(fields, collapse = ";"), "$"))
})

test_that("the Simples fixture covers the cases found in the source", {
  simples <- utils::read.csv(
    test_path("fixtures", "simples.csv"),
    header = FALSE,
    sep = ";",
    colClasses = "character",
    col.names = c(
      "key",
      "simples",
      "simples_start",
      "simples_end",
      "mei",
      "mei_start",
      "mei_end"
    )
  )
  dates <- simples[c("simples_start", "simples_end", "mei_start", "mei_end")]
  missing <- dates == "00000000"
  file_date <- "20261114"
  day_before <- function(end, start) {
    days <- as.Date(start, "%Y%m%d") - as.Date(end, "%Y%m%d")
    return(!is.na(days) & days == 1)
  }

  expect_true(all(colSums(missing) > 0))
  # Dates after the file date, for companies still in the regime.
  expect_true(any(simples$simples == "S" & simples$simples_end > file_date))
  expect_true(any(simples$mei == "S" & simples$mei_end > file_date))
  expect_true(any(simples$simples_start > file_date))
  # Exclusion one day before the option.
  expect_true(any(day_before(simples$simples_end, simples$simples_start)))
  expect_true(any(day_before(simples$mei_end, simples$mei_start)))
  # MEI without Simples, with and without Simples dates.
  mei_only <- simples$simples == "N" & simples$mei == "S"
  no_simples_dates <- missing[, "simples_start"] & missing[, "simples_end"]
  expect_true(any(mei_only & no_simples_dates))
  expect_true(any(mei_only & !missing[, "simples_start"]))
  expect_setequal(
    paste0(simples$simples, simples$mei),
    c("NN", "NS", "SN", "SS")
  )
  # A key that looks like a missing date, and the company in empresas.csv.
  expect_in(c("00000000", "00012345"), simples$key)
  expect_identical(anyDuplicated(simples$key), 0L)
})

test_that("unknown schemas fail before source access", {
  expect_snapshot(error = TRUE, empresasbr:::cnpj_schema("nonsense"))
})

test_that("the tax regime schema keeps identifiers as text and counts as integers", {
  expect_identical(
    cnpj_schema("regime_tributario"),
    data.frame(
      column = c(
        "ano",
        "cnpj",
        "cnpj_da_scp",
        "forma_de_tributacao",
        "quantidade_de_escrituracoes"
      ),
      type = c("INTEGER", "VARCHAR", "VARCHAR", "VARCHAR", "INTEGER"),
      cleaning = c("integer", "none", "none", "none", "integer")
    )
  )
})

test_that("the tax regime key is the year, the company and the SCP", {
  expect_identical(
    cnpj_keys[["regime_tributario"]],
    c("ano", "cnpj", "cnpj_da_scp")
  )
})

test_that("the ECF archives have the source's names, entries and date", {
  dir <- local_ecf_dir()
  expect_setequal(
    list.files(dir),
    c(
      "entidades-lucro-arbitrado.zip",
      "entidades-lucro-presumido.zip",
      "entidades-lucro-real.zip"
    )
  )
  entries <- lapply(
    file.path(
      dir,
      c(
        "entidades-lucro-arbitrado.zip",
        "entidades-lucro-presumido.zip",
        "entidades-lucro-real.zip"
      )
    ),
    utils::unzip,
    list = TRUE
  )
  expect_identical(
    lapply(entries, function(x) x$Name),
    list(
      "Lucro Arbitrado.csv",
      c("Lucro Presumido 2023.csv", "Lucro Presumido 2024.csv"),
      "Lucro Real.csv"
    )
  )
  dates <- unlist(lapply(entries, function(x) format(x$Date, "%Y-%m-%d")))
  expect_identical(dates, rep("2026-01-15", 4))
})

test_that("the ECF fixtures keep the source's bytes", {
  bytes <- read_ecf_bytes(local_ecf_dir())
  expect_length(bytes, 4)
  for (file in names(bytes)) {
    codes <- as.integer(bytes[[file]])
    # Printable ASCII and line endings only.
    expect_true(all(codes %in% c(10L, 13L, 32:126)), info = file)
    expect_false(any(bytes[[file]] == charToRaw('"')), info = file)
    # Four delimiters per line, header included.
    lines <- sum(codes == 10L)
    expect_gt(lines, 1)
    expect_equal(codes[length(codes)], 10L, info = file)
    expect_equal(sum(bytes[[file]] == charToRaw(",")), 4 * lines, info = file)
    # CRLF on every line of Lucro Arbitrado.csv, and nowhere else.
    before_lf <- codes[which(codes == 10L) - 1L]
    crlf <- file == "Lucro Arbitrado.csv"
    expect_equal(sum(before_lf == 13L), if (crlf) lines else 0, info = file)
    expect_equal(sum(codes == 13L), if (crlf) lines else 0, info = file)
  }
})

test_that("every ECF header matches the tax regime schema", {
  bytes <- read_ecf_bytes(local_ecf_dir())
  columns <- cnpj_schema("regime_tributario")$column
  for (file in names(bytes)) {
    header <- strsplit(rawToChar(bytes[[file]]), "\r?\n")[[1]][[1]]
    expect_identical(strsplit(header, ",")[[1]], columns, info = file)
  }
})

test_that("the ECF fixtures reproduce the source's identifiers and SCP rows", {
  rows <- read_ecf_rows(local_ecf_dir())
  expect_equal(
    grepl("^[0-9]{2}[.][0-9]{3}[.][0-9]{3}/[0-9]{4}-[0-9]{2}$", rows$cnpj),
    rep(TRUE, nrow(rows))
  )
  expect_true("28.000.008/0002-00" %in% rows$cnpj)

  # The SCP column lost its leading zeros, and 0 means no SCP.
  scp <- rows[rows$cnpj == "29.000.009/0001-00", ]
  expect_identical(
    scp$cnpj_da_scp,
    c("0", "31000001000100", "320000000100", "100")
  )
  expect_identical(scp$ano, rep("2024", 4))

  # Two CNPJs of one company in the same year.
  branches <- rows[startsWith(rows$cnpj, "28.000.008/"), ]
  expect_identical(
    branches$cnpj,
    c("28.000.008/0001-00", "28.000.008/0002-00")
  )
  expect_identical(branches$ano, c("2024", "2024"))

  expect_setequal(rows$quantidade_de_escrituracoes, c("1", "2", "3"))
  # The company in the other fixtures.
  expect_equal(sum(rows$cnpj == "00.012.345/0001-09"), 1)
})

test_that("each ECF tax regime label appears in every file it names", {
  rows <- read_ecf_rows(local_ecf_dir())
  expect_setequal(
    rows$forma_de_tributacao,
    c(
      "LUCRO ARBITRADO",
      "LUCRO PRESUMIDO",
      "LUCRO REAL",
      "LUCRO PRESUMIDO/ARBITRADO",
      "LUCRO PRESUMIDO/REAL",
      "LUCRO REAL/ARBITRADO",
      "LUCRO PRESUMIDO/REAL/ARBITRADO"
    )
  )
  rows$regime <- toupper(sub("^Lucro ([A-Za-z]+).*$", "\\1", rows$file))
  filings <- split(
    rows,
    rows[c("ano", "cnpj", "cnpj_da_scp", "forma_de_tributacao")],
    drop = TRUE
  )
  for (filing in filings) {
    label <- filing$forma_de_tributacao[[1]]
    named <- strsplit(sub("^LUCRO ", "", label), "/")[[1]]
    expect_identical(
      sort(filing$regime),
      sort(named),
      info = paste(filing$cnpj[[1]], label)
    )
  }
})

test_that("the tax regime key finds repeated labels and conflicting regimes", {
  rows <- read_ecf_rows(local_ecf_dir())
  key <- do.call(paste, rows[cnpj_keys[["regime_tributario"]]])
  repeated <- rows[key %in% key[duplicated(key)], ]
  labels <- lapply(
    split(repeated$forma_de_tributacao, repeated$cnpj),
    sort
  )
  conflicting <- lengths(lapply(labels, unique)) > 1

  # Mixed labels repeat across the files they name.
  expect_identical(
    labels[!conflicting],
    list(
      "22.000.002/0001-00" = rep("LUCRO PRESUMIDO/ARBITRADO", 2),
      "23.000.003/0001-00" = rep("LUCRO REAL/ARBITRADO", 2),
      "24.000.004/0001-00" = rep("LUCRO PRESUMIDO/REAL/ARBITRADO", 3),
      "25.000.005/0001-00" = rep("LUCRO PRESUMIDO/REAL", 2)
    )
  )
  expect_identical(
    labels[conflicting],
    list(
      "26.000.006/0001-00" = c(
        "LUCRO PRESUMIDO",
        "LUCRO PRESUMIDO/REAL",
        "LUCRO PRESUMIDO/REAL"
      ),
      "27.000.007/0001-00" = c("LUCRO PRESUMIDO", "LUCRO REAL")
    )
  )

  # The first conflict sits within one file, the second across two.
  within <- rows[
    rows$cnpj == "26.000.006/0001-00" & rows$file == "Lucro Presumido 2024.csv",
  ]
  expect_identical(
    within$forma_de_tributacao,
    c("LUCRO PRESUMIDO", "LUCRO PRESUMIDO/REAL")
  )
  across <- rows[rows$cnpj == "27.000.007/0001-00", ]
  expect_identical(
    across$file,
    c("Lucro Presumido 2024.csv", "Lucro Real.csv")
  )
})

test_that("the tax regime integer columns cast without loss", {
  rows <- read_ecf_rows(local_ecf_dir())
  schema <- cnpj_schema("regime_tributario")
  integers <- schema$column[schema$cleaning == "integer"]
  expect_identical(integers, c("ano", "quantidade_de_escrituracoes"))
  for (column in integers) {
    expect_identical(
      as.character(as.integer(rows[[column]])),
      rows[[column]],
      info = column
    )
  }
})

test_that("the schema of immune and exempt entities follows the source", {
  expect_identical(
    cnpj_schema("imunes_isentas"),
    data.frame(
      column = imunes_columns,
      type = c(
        rep("VARCHAR", 3),
        rep("DATE", 2),
        rep("VARCHAR", 6),
        "INTEGER"
      ),
      cleaning = c(
        rep("none", 3),
        rep("date_dmy", 2),
        rep("none", 4),
        "pad_cnae",
        "none",
        "integer"
      )
    )
  )
})

test_that("the key of immune and exempt entities is the return and its period", {
  expect_identical(
    cnpj_keys[["imunes_isentas"]],
    c("cnpj", "cod_scp", "dt_ini", "dt_fin")
  )
})

test_that("the immune and exempt fixtures keep the source's bytes", {
  bytes <- read_ecf_bytes(local_imunes_dir(), imunes_archives)
  expect_named(
    bytes,
    c(
      "imunes-e-isentas-2015-2016.csv",
      "imunes-e-isentas-2023-2024.csv",
      "imunes-e-isentas-2025.csv"
    ),
    ignore.order = TRUE
  )
  for (file in names(bytes)) {
    codes <- as.integer(bytes[[file]])
    # LF is the only ASCII control byte, and there is no BOM.
    expect_true(all(codes == 10L | codes >= 32L), info = file)
    expect_false(any(codes == 127L), info = file)
    expect_true(validUTF8(rawToChar(bytes[[file]])), info = file)
    expect_equal(codes[length(codes)], 10L, info = file)
    # Twelve fields per line, header included.
    lines <- strsplit(rawToChar(bytes[[file]]), "\n", useBytes = TRUE)[[1]]
    expect_identical(lines[[1]], paste(imunes_columns, collapse = "|"))
    expect_identical(
      lengths(regmatches(lines, gregexpr("|", lines, fixed = TRUE))),
      rep(11L, length(lines)),
      info = file
    )
  }

  # The UTF-8 bytes of the broken accents, the ordinal and the no-break space.
  has_bytes <- function(file, pattern) {
    hex <- paste(format(bytes[[file]]), collapse = " ")
    return(grepl(pattern, hex, fixed = TRUE))
  }
  expect_true(has_bytes(
    "imunes-e-isentas-2015-2016.csv",
    "41 53 53 4f 43 49 41 41 c2 87 41 c2 83 4f"
  ))
  expect_true(has_bytes("imunes-e-isentas-2025.csv", "4e c2 ba 20"))
  # The no-break space is the last character of the field.
  expect_true(has_bytes("imunes-e-isentas-2025.csv", "c2 a0 7c"))
})

# The two check digits of a CNPJ with 14 digits.
cnpj_check_digits <- function(cnpj) {
  digits <- as.integer(strsplit(cnpj, "")[[1]][1:12])
  for (i in 1:2) {
    weights <- rep_len(2:9, length(digits))
    rest <- sum(rev(digits) * weights) %% 11
    digits <- c(digits, if (rest < 2) 0L else 11L - rest)
  }
  return(paste(digits[13:14], collapse = ""))
}

test_that("no CNPJ in the immune and exempt fixtures is valid", {
  # Two numbers worked out by hand, to test the function above.
  expect_identical(cnpj_check_digits("00000000000000"), "00")
  expect_identical(cnpj_check_digits("99999999999962"), "62")
  rows <- read_imunes_rows()
  digits <- gsub("[^0-9]", "", c(rows$cnpj, rows$cod_scp))
  digits <- unique(digits[nchar(digits) >= 13])
  digits <- paste0(strrep("0", 14 - nchar(digits)), digits)
  for (cnpj in digits) {
    expect_false(substr(cnpj, 13, 14) == cnpj_check_digits(cnpj), info = cnpj)
  }
})

test_that("the immune and exempt fixtures cover the cases found in the source", {
  rows <- read_imunes_rows()
  expect_equal(nrow(rows), 18)
  expect_equal(
    grepl("^[0-9]{2}[.][0-9]{3}[.][0-9]{3}/[0-9]{4}-[0-9]{2}$", rows$cnpj),
    rep(TRUE, nrow(rows))
  )

  expect_in(
    c(
      "\"ALFA\" CENTRO DE APOIO FICTICIO",
      "\"INSTITUTO BETA FICTICIO\"",
      "ASSOCIAA\u0087A\u0083O GAMA FICTICIA",
      "ESCOLA FICTICIA N\u00ba 10",
      "LAR FICTICIO KAPA\u00a0"
    ),
    rows$razao_social
  )

  # Codes that lost the leading zero, in two of the CSVs, and one that kept it.
  expect_equal(sum(nchar(rows$cnae) == 6), 3)
  expect_length(unique(rows$file[nchar(rows$cnae) == 6]), 2)
  expect_true("0111301" %in% rows$cnae)
  expect_in(nchar(rows$cnae), 6:7)

  expect_setequal(
    rows$cod_scp,
    c("0", "1", "3000001000100", "42000001000100")
  )
  expect_identical(rows$tipo_entidade[rows$cod_tipo_entidade == "16"], "")
  expect_equal(sum(rows$tipo_entidade == ""), 1)
  # The company in the other fixtures.
  expect_equal(sum(rows$cnpj == "00.012.345/0001-09"), 1)

  years <- substr(rows$dt_ini, 7, 10)
  expect_identical(rows$f0000_ano, years)
  expect_identical(rows$f0000_ano, substr(rows$dt_fin, 7, 10))
})

test_that("the immune and exempt fixtures need every column of the key", {
  rows <- read_imunes_rows()
  key <- c("cnpj", "cod_scp", "dt_ini", "dt_fin")
  expect_identical(anyDuplicated(rows[key]), 0L)
  for (column in setdiff(key, "cnpj")) {
    expect_gt(
      anyDuplicated(rows[setdiff(key, column)]),
      0L,
      label = paste("the first repeated key without", column)
    )
  }

  periods <- function(cnpj) {
    data <- rows[rows$cnpj == cnpj, c("dt_ini", "dt_fin", "forma_trib")]
    return(paste(data$dt_ini, data$dt_fin, data$forma_trib))
  }
  # A year split into two periods.
  expect_identical(
    periods("41.000.015/0001-00"),
    c(
      "01/01/2023 31/08/2023 IMUNE DE IRPJ",
      "01/09/2023 31/12/2023 IMUNE DE IRPJ"
    )
  )
  # Two periods with the same start.
  expect_identical(
    periods("41.000.006/0001-00"),
    c(
      "01/01/2024 26/09/2024 ISENTO DO IRPJ",
      "01/01/2024 31/12/2024 ISENTO DO IRPJ"
    )
  )
  # Two regimes in one year.
  expect_identical(
    periods("41.000.007/0001-00"),
    c(
      "01/01/2024 31/12/2024 IMUNE DE IRPJ",
      "01/09/2024 31/12/2024 ISENTO DO IRPJ"
    )
  )
})
