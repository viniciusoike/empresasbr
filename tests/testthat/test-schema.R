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
