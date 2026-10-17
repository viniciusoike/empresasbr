# Opens an in-memory DuckDB connection with small establishment, company and
# lookup tables, written as the build would type them.
local_derived_con <- function(env = parent.frame()) {
  con <- DBI::dbConnect(suppressMessages(duckdb::duckdb()))
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE), envir = env)
  tables <- list(
    estabelecimentos = data.frame(
      cnpj_basico = c("00012345", "00012345", "00067890"),
      cnpj_ordem = c("0001", "0002", "0001"),
      cnpj_dv = c("09", "71", "05"),
      matriz_filial = c("1", "2", "1"),
      situacao_cadastral = c("02", "08", "04"),
      motivo_situacao_cadastral = c("00", "01", "99"),
      pais = c("", "105", ""),
      cnae_fiscal = c("4711301", "4711301", "6201501"),
      cnae_fiscal_secundaria = c("4712100,4723700", "", "6202300"),
      municipio = c("7107", "1182", "9707")
    ),
    empresas = data.frame(
      cnpj_basico = c("00012345", "00067890"),
      razao_social = c("Mercado A", "Software B"),
      natureza_juridica = c("2062", "2135"),
      qualificacao_responsavel = c("49", "50"),
      porte_empresa = c("01", "")
    ),
    cnaes = data.frame(
      codigo = c("4711301", "6201501"),
      descricao = c("Hipermercados", "Desenvolvimento de software")
    ),
    motivos = data.frame(
      codigo = c("00", "01"),
      descricao = c("SEM MOTIVO", "EXTINCAO")
    ),
    paises = data.frame(codigo = "105", descricao = "BRASIL"),
    naturezas = data.frame(
      codigo = "2062",
      descricao = "Sociedade Empresária Limitada"
    ),
    qualificacoes = data.frame(
      codigo = "49",
      descricao = "Sócio-Administrador"
    ),
    municipios = data.frame(
      codigo = c("7107", "1182"),
      descricao = c("SAO PAULO", "BOA ESPERANCA DO NORTE")
    )
  )
  for (table in names(tables)) {
    DBI::dbWriteTable(con, table, tables[[table]])
  }
  return(con)
}

test_that("cnpj_add_cnpj() adds the 14-digit CNPJ after its parts", {
  con <- local_derived_con()
  query <- dplyr::tbl(con, "estabelecimentos") |>
    dplyr::select("cnpj_basico", "cnpj_ordem", "cnpj_dv", "uf" = "municipio") |>
    cnpj_add_cnpj()
  expect_s3_class(query, "tbl_sql")
  result <- dplyr::collect(query)
  expect_identical(
    names(result),
    c("cnpj_basico", "cnpj_ordem", "cnpj_dv", "cnpj", "uf")
  )
  expect_identical(
    result$cnpj,
    c("00012345000109", "00012345000271", "00067890000105")
  )
})

test_that("cnpj_add_ibge() maps RFB municipality codes to IBGE codes", {
  con <- local_derived_con()
  result <- dplyr::tbl(con, "estabelecimentos") |>
    dplyr::select("cnpj_basico", "municipio", "pais") |>
    cnpj_add_ibge() |>
    dplyr::arrange(.data$municipio) |>
    dplyr::collect()
  expect_identical(
    names(result),
    c("cnpj_basico", "municipio", "municipio_ibge", "pais")
  )
  # 9707 is EXTERIOR, which has no IBGE code.
  expect_identical(result$municipio, c("1182", "7107", "9707"))
  expect_identical(result$municipio_ibge, c("5101837", "3550308", NA))
})

test_that("the bundled crosswalk maps each RFB code to one IBGE code", {
  crosswalk <- cnpj_municipios_ibge()
  expect_identical(names(crosswalk), c("codigo", "municipio_ibge"))
  expect_gt(nrow(crosswalk), 5500L)
  expect_false(anyDuplicated(crosswalk$codigo) > 0L)
  expect_false(anyDuplicated(crosswalk$municipio_ibge) > 0L)
  expect_true(all(grepl("^[0-9]{4}$", crosswalk$codigo)))
  expect_true(all(grepl("^[1-5][0-9]{6}$", crosswalk$municipio_ibge)))
})

test_that("cnpj_add_labels() labels lookup and fixed-code columns", {
  con <- local_derived_con()
  result <- dplyr::tbl(con, "estabelecimentos") |>
    cnpj_add_labels() |>
    dplyr::arrange(.data$cnpj_ordem, .data$cnpj_basico) |>
    dplyr::collect()
  expect_identical(
    names(result)[1:8],
    c(
      "cnpj_basico",
      "cnpj_ordem",
      "cnpj_dv",
      "matriz_filial",
      "matriz_filial_descricao",
      "situacao_cadastral",
      "situacao_cadastral_descricao",
      "motivo_situacao_cadastral"
    )
  )
  expect_identical(
    result$matriz_filial_descricao,
    c("MATRIZ", "MATRIZ", "FILIAL")
  )
  expect_identical(
    result$situacao_cadastral_descricao,
    c("ATIVA", "INAPTA", "BAIXADA")
  )
  expect_identical(
    result$motivo_situacao_cadastral_descricao,
    c("SEM MOTIVO", NA, "EXTINCAO")
  )
  expect_identical(result$pais_descricao, c(NA, NA, "BRASIL"))
  expect_identical(
    result$cnae_fiscal_descricao,
    c("Hipermercados", "Desenvolvimento de software", "Hipermercados")
  )
  expect_identical(
    result$municipio_descricao,
    c("SAO PAULO", NA, "BOA ESPERANCA DO NORTE")
  )
  expect_identical(nrow(result), 3L)
})

test_that("cnpj_add_labels() labels company columns", {
  con <- local_derived_con()
  result <- dplyr::tbl(con, "empresas") |>
    cnpj_add_labels() |>
    dplyr::arrange(.data$cnpj_basico) |>
    dplyr::collect()
  expect_identical(
    result$natureza_juridica_descricao,
    c("Sociedade Empresária Limitada", NA)
  )
  expect_identical(
    result$qualificacao_responsavel_descricao,
    c("Sócio-Administrador", NA)
  )
  expect_identical(result$porte_empresa_descricao, c("MICRO EMPRESA", NA))
})

test_that("cnpj_add_labels() requires lookup tables and labelled columns", {
  con <- local_derived_con()
  DBI::dbRemoveTable(con, "cnaes")
  expect_error(
    cnpj_add_labels(dplyr::tbl(con, "estabelecimentos")),
    "cnaes"
  )
  expect_error(
    cnpj_add_labels(dplyr::tbl(con, "paises")),
    "no column"
  )
})

test_that("cnpj_cnaes_secundarias() returns one row per secondary CNAE", {
  con <- local_derived_con()
  query <- dplyr::tbl(con, "estabelecimentos") |>
    dplyr::filter(.data$cnpj_basico == "00012345") |>
    cnpj_cnaes_secundarias()
  expect_s3_class(query, "tbl_sql")
  result <- dplyr::collect(query)
  expect_identical(
    names(result),
    c("cnpj_basico", "cnpj_ordem", "cnpj_dv", "cnae_secundaria")
  )
  expect_identical(result$cnpj_ordem, c("0001", "0001"))
  expect_identical(sort(result$cnae_secundaria), c("4712100", "4723700"))
  all <- dplyr::collect(cnpj_cnaes_secundarias(dplyr::tbl(
    con,
    "estabelecimentos"
  )))
  expect_identical(nrow(all), 3L)
})

test_that("derived helpers validate their input", {
  con <- local_derived_con()
  expect_error(cnpj_add_cnpj(data.frame(cnpj_basico = "1")), "lazy")
  expect_error(cnpj_add_cnpj(dplyr::tbl(con, "empresas")), "cnpj_ordem")
  expect_error(cnpj_add_ibge(dplyr::tbl(con, "empresas")), "municipio")
  expect_error(
    cnpj_cnaes_secundarias(dplyr::tbl(con, "empresas")),
    "cnae_fiscal_secundaria"
  )
})

test_that("cnpj_tbl() connections include lookup tables for labels", {
  dir <- local_month_dir()
  suppressMessages(cnpj_build("2026-09", tables = all_tables, dir = dir))
  query <- cnpj_tbl("estabelecimentos", dir = dir)
  on.exit(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  result <- dplyr::collect(cnpj_add_labels(query))
  expect_identical(result$situacao_cadastral_descricao, "ATIVA")
  expect_false(DBI::dbExistsTable(dbplyr::remote_con(query), "socios"))
})

test_that("cnpj_estabelecimentos_full() joins companies, codes and labels", {
  dir <- local_month_dir()
  suppressMessages(cnpj_build("2026-09", tables = all_tables, dir = dir))
  query <- cnpj_estabelecimentos_full(month = "2026-09", dir = dir)
  on.exit(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  expect_s3_class(query, "tbl_sql")
  result <- dplyr::collect(query)
  expect_identical(nrow(result), 1L)
  expect_identical(result$cnpj, "00012345000109")
  expect_identical(result$municipio_ibge, "3550308")
  expect_identical(result$razao_social, "Razão \"Árvore\"")
  expect_identical(result$matriz_filial_descricao, "MATRIZ")
  expect_identical(result$porte_empresa_descricao, "MICRO EMPRESA")
  # The fixture codes are absent from the fixture lookup tables.
  expect_identical(result$cnae_fiscal_descricao, NA_character_)
  expect_false("socios" %in% DBI::dbListTables(dbplyr::remote_con(query)))
})
