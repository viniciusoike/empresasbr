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

test_that("unknown schemas fail before source access", {
  expect_snapshot(error = TRUE, empresasbr:::cnpj_schema("nonsense"))
})
