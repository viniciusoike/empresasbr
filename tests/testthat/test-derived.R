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

test_that("cnpj_add_labels() labels secondary CNAEs", {
  con <- local_derived_con()
  DBI::dbAppendTable(
    con,
    "cnaes",
    data.frame(codigo = "4712100", descricao = "Minimercados")
  )
  # Two establishments now share the code 4712100.
  DBI::dbExecute(
    con,
    "UPDATE estabelecimentos SET cnae_fiscal_secundaria = '4712100'
    WHERE cnpj_ordem = '0002'"
  )
  secondary <- cnpj_cnaes_secundarias(dplyr::tbl(con, "estabelecimentos"))
  result <- secondary |>
    cnpj_add_labels() |>
    dplyr::arrange(.data$cnae_secundaria, .data$cnpj_ordem) |>
    dplyr::collect()
  expect_identical(
    names(result),
    c(colnames(secondary), "cnae_secundaria_descricao")
  )
  # The labels keep every row.
  expect_identical(
    result[, colnames(secondary)],
    secondary |>
      dplyr::arrange(.data$cnae_secundaria, .data$cnpj_ordem) |>
      dplyr::collect()
  )
  expect_identical(
    result$cnae_secundaria,
    c("4712100", "4712100", "4723700", "6202300")
  )
  # The lookup table has only the first code.
  expect_identical(
    result$cnae_secundaria_descricao,
    c("Minimercados", "Minimercados", NA, NA)
  )

  counts <- secondary |>
    dplyr::count(.data$cnae_secundaria) |>
    cnpj_add_labels()
  expect_identical(
    colnames(counts),
    c("cnae_secundaria", "cnae_secundaria_descricao", "n")
  )

  DBI::dbAppendTable(
    con,
    "cnaes",
    data.frame(codigo = "4712100", descricao = "Mercearias")
  )
  expect_error(cnpj_add_labels(secondary), "more than one row")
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

test_that("cnpj_estabelecimentos_full() stops at an incomplete table", {
  # It joins the companies, and the lookup tables for the labels.
  archives <- c(
    estabelecimentos = "Estabelecimentos1.zip",
    empresas = "Empresas1.zip",
    cnaes = "Cnaes2.zip"
  )
  for (table in names(archives)) {
    dir <- local_incomplete_month(archives[table], tables = all_tables)
    drop_sources(file.path(dir, "2026-09"))
    expect_incomplete(
      cnpj_estabelecimentos_full(dir = dir),
      table,
      "2026-09"
    )
    local_published_build(dir)
    expect_incomplete(
      cnpj_estabelecimentos_full("2026-09", base_url = published_url),
      table,
      "2026-09",
      published = TRUE
    )
  }
})

# Simples and tax regime ------------------------------------------------------

# A directory with the 2026-09 month and an ECF snapshot with both tables, all
# built from the fixtures. Company 00012345 is in every table that has
# companies.
local_regime_build <- function(env = parent.frame()) {
  dir <- local_month_dir(env = env)
  record_build("2026-09", tables = all_tables, dir = dir)
  ecf_tables <- c("regime_tributario", "imunes_isentas")
  local_ecf_server()
  download_ecf(dir, tables = ecf_tables)
  record_build(tables = ecf_tables, dir = dir)
  return(dir)
}

# A connection to that build. The empresas fixture has one company, so the
# connection also gets a `companies` table with the keys in `cnpj_basico`.
local_regime_build_con <- function(
  cnpj_basico = "00012345",
  env = parent.frame()
) {
  con <- cnpj_connect("2026-09", dir = local_regime_build(env = env))
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE), envir = env)
  DBI::dbWriteTable(con, "companies", data.frame(cnpj_basico = cnpj_basico))
  return(con)
}

# The check digits are wrong, as in the fixtures.
punctuate_cnpj <- function(cnpj_basico) {
  return(sub("(..)(...)(...)", "\\1.\\2.\\3/0001-00", cnpj_basico))
}

# Rows of the two ECF tables, with the types that the build gives them.
lucro_rows <- function(ano, cnpj_basico, label, scp = "0") {
  return(data.frame(
    ano = as.integer(ano),
    cnpj = punctuate_cnpj(cnpj_basico),
    cnpj_da_scp = scp,
    forma_de_tributacao = label,
    quantidade_de_escrituracoes = 1L
  ))
}

imunes_rows <- function(ano, cnpj_basico, label, scp = "0") {
  return(data.frame(
    cnpj = punctuate_cnpj(cnpj_basico),
    cod_scp = scp,
    dt_ini = as.Date(paste0(ano, "-01-01")),
    dt_fin = as.Date(paste0(ano, "-12-31")),
    forma_trib = label,
    f0000_ano = as.integer(ano)
  ))
}

# Opens the connection of local_derived_con() with small Simples and ECF tables.
# In 2023 and 2024, companies 51000001 to 51000005 have the five single regimes,
# one each. `lucro` and `imunes` add rows to the ECF tables.
local_regime_con <- function(
  lucro = NULL,
  imunes = NULL,
  env = parent.frame()
) {
  con <- local_derived_con(env = env)
  lucro_companies <- c("51000001", "51000002", "51000003")
  lucro_labels <- c("LUCRO ARBITRADO", "LUCRO PRESUMIDO", "LUCRO REAL")
  imunes_companies <- c("51000004", "51000005")
  imunes_labels <- c("IMUNE DE IRPJ", "ISENTO DO IRPJ")
  tables <- list(
    simples = data.frame(
      cnpj_basico = c("00012345", "51000001"),
      opcao_simples = c("S", "N"),
      opcao_mei = c("N", "N")
    ),
    regime_tributario = rbind(
      lucro_rows(2023, lucro_companies, lucro_labels),
      lucro_rows(2024, lucro_companies, lucro_labels),
      lucro
    ),
    imunes_isentas = rbind(
      imunes_rows(2023, imunes_companies, imunes_labels),
      imunes_rows(2024, imunes_companies, imunes_labels),
      imunes
    )
  )
  for (table in names(tables)) {
    DBI::dbWriteTable(con, table, tables[[table]])
  }
  return(con)
}

# Runs cnpj_add_regime() and returns its table and its warnings. Each warning is
# on one line.
record_regime <- function(...) {
  warnings <- character()
  query <- withCallingHandlers(
    cnpj_add_regime(...),
    warning = function(w) {
      warnings <<- c(warnings, one_line(w))
      invokeRestart("muffleWarning")
    }
  )
  return(list(query = query, warnings = warnings))
}

# cnpj_add_regime() without the coverage warning, which every year of the
# fixtures gives.
add_regime <- function(...) {
  return(record_regime(...)$query)
}

# The text of the error that `code` gives, on one line.
error_text <- function(code) {
  return(one_line(expect_error(code)))
}

one_line <- function(condition) {
  return(trimws(gsub("[[:space:]]+", " ", conditionMessage(condition))))
}

# The values of `column` in a lazy table, named by company.
company_values <- function(query, column) {
  rows <- query |>
    dplyr::arrange(.data$cnpj_basico) |>
    dplyr::collect()
  return(stats::setNames(rows[[column]], rows$cnpj_basico))
}

single_regimes <- c(
  "IMUNE DE IRPJ",
  "ISENTO DO IRPJ",
  "LUCRO ARBITRADO",
  "LUCRO PRESUMIDO",
  "LUCRO REAL"
)

test_that("cnpj_add_simples() adds the options of each company", {
  expected <- list(
    opcao_simples = c(
      "00000000" = "N",
      "00012345" = "S",
      "99990001" = "S",
      "99990002" = "S",
      "99990003" = "N",
      "99990004" = "S",
      "99990005" = "N",
      "99990006" = "N",
      # Not in simples.
      "99990009" = NA
    ),
    opcao_mei = c(
      "00000000" = "N",
      "00012345" = "N",
      "99990001" = "S",
      "99990002" = "N",
      "99990003" = "N",
      "99990004" = "N",
      "99990005" = "S",
      "99990006" = "S",
      "99990009" = NA
    )
  )
  con <- local_regime_build_con(names(expected$opcao_simples))
  query <- cnpj_add_simples(dplyr::tbl(con, "companies"))
  expect_s3_class(query, "tbl_sql")
  expect_identical(
    colnames(query),
    c("cnpj_basico", "opcao_simples", "opcao_mei")
  )
  for (column in names(expected)) {
    expect_identical(company_values(query, column), expected[[column]])
  }
})

test_that("cnpj_add_regime() adds the regime of the requested year", {
  # One value per year, in the order of `years`. `NA` is a company without a
  # return of its own in that year.
  years <- c(2016, 2023, 2024, 2025)
  expected <- list(
    # In both tables in 2023.
    "00012345" = c(NA, "ISENTO DO IRPJ; LUCRO PRESUMIDO", NA, NA),
    "21000001" = c("LUCRO ARBITRADO", "LUCRO ARBITRADO", NA, NA),
    # The same mixed label in two source files.
    "22000002" = c(NA, "LUCRO PRESUMIDO/ARBITRADO", NA, NA),
    "23000003" = c(NA, NA, "LUCRO REAL/ARBITRADO", NA),
    "24000004" = c(NA, NA, "LUCRO PRESUMIDO/REAL/ARBITRADO", NA),
    # Two labels in regime_tributario, one of them in two source files.
    "26000006" = c(NA, NA, "LUCRO PRESUMIDO; LUCRO PRESUMIDO/REAL", NA),
    "27000007" = c(NA, NA, "LUCRO PRESUMIDO; LUCRO REAL", NA),
    # Two establishments with the same label.
    "28000008" = c(NA, NA, "LUCRO PRESUMIDO", NA),
    # One return of its own and three of SCPs.
    "29000009" = c(NA, NA, "LUCRO REAL", NA),
    "41000003" = c("ISENTO DO IRPJ", NA, NA, NA),
    # Two labels in imunes_isentas.
    "41000007" = c(NA, NA, "IMUNE DE IRPJ; ISENTO DO IRPJ", NA),
    # The return is of establishment 0002.
    "41000010" = c(NA, NA, NA, "IMUNE DE IRPJ"),
    # Two periods with the same label.
    "41000015" = c(NA, "IMUNE DE IRPJ", NA, NA),
    # In no ECF table.
    "99990001" = c(NA_character_, NA, NA, NA)
  )
  con <- local_regime_build_con(names(expected))
  companies <- dplyr::tbl(con, "companies")
  for (i in seq_along(years)) {
    query <- add_regime(companies, years[[i]])
    expect_s3_class(query, "tbl_sql")
    expect_identical(colnames(query), c("cnpj_basico", "regime_tributario"))
    expect_identical(
      company_values(query, "regime_tributario"),
      vapply(expected, `[[`, character(1), i),
      info = years[[i]]
    )
  }
})

test_that("both helpers work with the tables, dplyr verbs and other helpers", {
  con <- local_regime_build_con()
  companies <- dplyr::tbl(con, "empresas") |>
    dplyr::filter(.data$porte_empresa == "01") |>
    dplyr::select("razao_social", "cnpj_basico") |>
    add_regime(2023) |>
    cnpj_add_simples() |>
    dplyr::filter(
      .data$opcao_simples == "S",
      .data$regime_tributario == "ISENTO DO IRPJ; LUCRO PRESUMIDO"
    )
  expect_s3_class(companies, "tbl_sql")
  expect_identical(
    as.data.frame(dplyr::collect(companies)),
    data.frame(
      razao_social = "Raz\u00e3o \"\u00c1rvore\"",
      cnpj_basico = "00012345",
      regime_tributario = "ISENTO DO IRPJ; LUCRO PRESUMIDO",
      opcao_simples = "S",
      opcao_mei = "N"
    )
  )

  labelled <- dplyr::tbl(con, "estabelecimentos") |>
    dplyr::filter(.data$uf == "SP") |>
    cnpj_add_cnpj() |>
    cnpj_add_ibge() |>
    cnpj_add_labels()
  establishments <- labelled |>
    cnpj_add_simples() |>
    add_regime(2023)
  expect_s3_class(establishments, "tbl_sql")
  # The new columns go at the end.
  expect_identical(
    colnames(establishments),
    c(colnames(labelled), "opcao_simples", "opcao_mei", "regime_tributario")
  )
  result <- dplyr::collect(establishments)
  expect_identical(result$cnpj, "00012345000109")
  expect_identical(result$municipio_ibge, "3550308")
  expect_identical(result$situacao_cadastral_descricao, "ATIVA")
  expect_identical(result$opcao_simples, "S")
  expect_identical(result$opcao_mei, "N")
  expect_identical(result$regime_tributario, "ISENTO DO IRPJ; LUCRO PRESUMIDO")

  # The other helpers also work on the result.
  after <- dplyr::tbl(con, "estabelecimentos") |>
    add_regime(2023) |>
    cnpj_add_simples() |>
    cnpj_add_ibge() |>
    dplyr::collect()
  expect_identical(after$municipio_ibge, "3550308")
  expect_identical(after$regime_tributario, "ISENTO DO IRPJ; LUCRO PRESUMIDO")
  expect_identical(after$opcao_simples, "S")
})

test_that("two years fit in one query", {
  con <- local_regime_con(
    lucro = rbind(
      lucro_rows(2023, "00012345", "LUCRO PRESUMIDO"),
      lucro_rows(2024, "00012345", "LUCRO REAL")
    )
  )
  result <- dplyr::tbl(con, "empresas") |>
    dplyr::select("cnpj_basico") |>
    cnpj_add_regime(2023) |>
    dplyr::rename(regime_2023 = "regime_tributario") |>
    cnpj_add_regime(2024) |>
    dplyr::arrange(.data$cnpj_basico) |>
    dplyr::collect()
  expect_identical(result$regime_2023, c("LUCRO PRESUMIDO", NA))
  expect_identical(result$regime_tributario, c("LUCRO REAL", NA))
})

test_that("the helpers read the tables only when the query runs", {
  con <- local_regime_con(
    lucro = lucro_rows(2024, "00012345", "LUCRO PRESUMIDO")
  )
  query <- dplyr::tbl(con, "empresas") |>
    cnpj_add_simples() |>
    cnpj_add_regime(2024)
  # Changes made after the calls appear in the result.
  DBI::dbExecute(con, "DELETE FROM empresas WHERE cnpj_basico = '00067890'")
  DBI::dbExecute(con, "UPDATE simples SET opcao_simples = 'N', opcao_mei = 'S'")
  DBI::dbExecute(
    con,
    paste(
      "UPDATE regime_tributario SET forma_de_tributacao = 'LUCRO REAL'",
      "WHERE cnpj = '00.012.345/0001-00'"
    )
  )
  DBI::dbAppendTable(
    con,
    "imunes_isentas",
    imunes_rows(2024, "00012345", "IMUNE DE IRPJ")
  )
  result <- dplyr::collect(query)
  expect_identical(result$cnpj_basico, "00012345")
  expect_identical(result$opcao_simples, "N")
  expect_identical(result$opcao_mei, "S")
  expect_identical(result$regime_tributario, "IMUNE DE IRPJ; LUCRO REAL")
})

test_that("cnpj_add_regime() joins every label of a company once, in order", {
  con <- local_regime_con(
    # Not in alphabetical order.
    lucro = rbind(
      lucro_rows(2024, "52000001", "LUCRO REAL"),
      lucro_rows(2024, "52000001", "LUCRO ARBITRADO"),
      lucro_rows(2024, "52000001", "LUCRO PRESUMIDO"),
      lucro_rows(2024, "52000002", c("LUCRO REAL", "LUCRO PRESUMIDO")),
      # The same label in both tables.
      lucro_rows(2024, "52000003", "ISENTO DO IRPJ"),
      # Another label in another year.
      lucro_rows(2023, "52000003", "LUCRO REAL")
    ),
    imunes = rbind(
      imunes_rows(2024, "52000002", c("ISENTO DO IRPJ", "IMUNE DE IRPJ")),
      imunes_rows(2024, "52000003", c("ISENTO DO IRPJ", "ISENTO DO IRPJ"))
    )
  )
  companies <- c("52000001", "52000002", "52000003")
  DBI::dbWriteTable(con, "companies", data.frame(cnpj_basico = companies))
  expect_identical(
    company_values(
      cnpj_add_regime(dplyr::tbl(con, "companies"), 2024),
      "regime_tributario"
    ),
    c(
      "52000001" = "LUCRO ARBITRADO; LUCRO PRESUMIDO; LUCRO REAL",
      "52000002" = paste(
        "IMUNE DE IRPJ",
        "ISENTO DO IRPJ",
        "LUCRO PRESUMIDO",
        "LUCRO REAL",
        sep = "; "
      ),
      "52000003" = "ISENTO DO IRPJ"
    )
  )
})

test_that("cnpj_add_regime() ignores the returns of SCPs", {
  scp <- "31000001000100"
  con <- local_regime_con(
    lucro = rbind(
      lucro_rows(2024, "53000001", "LUCRO PRESUMIDO", scp = scp),
      lucro_rows(2024, "53000003", "LUCRO REAL"),
      lucro_rows(2024, "53000003", "LUCRO PRESUMIDO", scp = scp)
    ),
    imunes = rbind(
      imunes_rows(2024, "53000002", "ISENTO DO IRPJ", scp = scp),
      imunes_rows(2024, "53000003", "IMUNE DE IRPJ", scp = "1")
    )
  )
  companies <- c("53000001", "53000002", "53000003")
  DBI::dbWriteTable(con, "companies", data.frame(cnpj_basico = companies))
  expect_identical(
    company_values(
      cnpj_add_regime(dplyr::tbl(con, "companies"), 2024),
      "regime_tributario"
    ),
    c("53000001" = NA, "53000002" = NA, "53000003" = "LUCRO REAL")
  )
})

test_that("cnpj_add_regime() matches companies whatever the CNPJ format", {
  unpunctuated <- lucro_rows(2024, "53000001", "LUCRO REAL")
  unpunctuated$cnpj <- gsub("[^0-9]", "", unpunctuated$cnpj)
  con <- local_regime_con(lucro = unpunctuated)
  companies <- c("51000001", "53000001")
  DBI::dbWriteTable(con, "companies", data.frame(cnpj_basico = companies))
  expect_identical(
    company_values(
      cnpj_add_regime(dplyr::tbl(con, "companies"), 2024),
      "regime_tributario"
    ),
    c("51000001" = "LUCRO ARBITRADO", "53000001" = "LUCRO REAL")
  )
})

test_that("cnpj_add_regime() matches CNPJs that have letters", {
  con <- local_regime_con(
    lucro = lucro_rows(2024, "12ABC345", "LUCRO REAL"),
    imunes = imunes_rows(2024, "A0000001", "IMUNE DE IRPJ")
  )
  # The digits of the first return alone start with 12345000, and the ones of
  # the second with 00000010.
  companies <- c("00000010", "12345000", "12ABC345", "A0000001")
  DBI::dbWriteTable(con, "companies", data.frame(cnpj_basico = companies))
  expect_identical(
    company_values(
      cnpj_add_regime(dplyr::tbl(con, "companies"), 2024),
      "regime_tributario"
    ),
    c(
      "00000010" = NA,
      "12345000" = NA,
      "12ABC345" = "LUCRO REAL",
      "A0000001" = "IMUNE DE IRPJ"
    )
  )
})

test_that("cnpj_add_simples() joins different values of a repeated company", {
  con <- local_regime_con()
  DBI::dbWriteTable(
    con,
    "simples",
    data.frame(
      cnpj_basico = rep(c("54000001", "54000002", "54000003"), c(2, 3, 1)),
      # Different in both columns, then in opcao_mei only.
      opcao_simples = c("S", "N", "S", "S", "S", "N"),
      opcao_mei = c("N", "S", "S", "N", "S", "N")
    ),
    overwrite = TRUE
  )
  companies <- c("54000001", "54000002", "54000003")
  DBI::dbWriteTable(con, "companies", data.frame(cnpj_basico = companies))
  query <- cnpj_add_simples(dplyr::tbl(con, "companies"))
  expect_identical(
    company_values(query, "opcao_simples"),
    c("54000001" = "N; S", "54000002" = "S", "54000003" = "N")
  )
  expect_identical(
    company_values(query, "opcao_mei"),
    c("54000001" = "N; S", "54000002" = "N; S", "54000003" = "N")
  )
})

test_that("the helpers keep every row of a table that repeats companies", {
  con <- local_regime_con(
    lucro = lucro_rows(2024, "00012345", c("LUCRO REAL", "LUCRO PRESUMIDO")),
    imunes = imunes_rows(2024, "00012345", "ISENTO DO IRPJ")
  )
  DBI::dbAppendTable(
    con,
    "simples",
    data.frame(cnpj_basico = "00012345", opcao_simples = "N", opcao_mei = "N")
  )
  regime <- "ISENTO DO IRPJ; LUCRO PRESUMIDO; LUCRO REAL"

  # Two establishments of 00012345 and one of a company in no other table.
  establishments <- dplyr::tbl(con, "estabelecimentos") |>
    cnpj_add_simples() |>
    cnpj_add_regime(2024) |>
    dplyr::arrange(.data$cnpj_basico, .data$cnpj_ordem) |>
    dplyr::collect()
  expect_identical(
    establishments$cnpj_basico,
    c("00012345", "00012345", "00067890")
  )
  expect_identical(establishments$cnpj_ordem, c("0001", "0002", "0001"))
  expect_identical(establishments$opcao_simples, c("N; S", "N; S", NA))
  expect_identical(establishments$opcao_mei, c("N", "N", NA))
  expect_identical(establishments$regime_tributario, c(regime, regime, NA))

  # Identical rows stay too.
  keys <- dplyr::tbl(con, "estabelecimentos") |>
    dplyr::select("cnpj_basico") |>
    cnpj_add_simples() |>
    cnpj_add_regime(2024)
  expect_identical(
    company_values(keys, "regime_tributario"),
    c("00012345" = regime, "00012345" = regime, "00067890" = NA)
  )
})

test_that("cnpj_add_regime() warns about regimes missing from the year", {
  con <- local_regime_build_con()
  companies <- dplyr::tbl(con, "companies")
  missing <- list(
    "2015" = setdiff(single_regimes, "ISENTO DO IRPJ"),
    "2016" = c("LUCRO PRESUMIDO", "LUCRO REAL"),
    # LUCRO REAL is there only in a mixed label.
    "2023" = "LUCRO REAL",
    # LUCRO ARBITRADO is there only in mixed labels.
    "2024" = "LUCRO ARBITRADO",
    "2025" = c("LUCRO ARBITRADO", "LUCRO PRESUMIDO", "LUCRO REAL")
  )
  for (year in names(missing)) {
    warnings <- record_regime(companies, as.integer(year))$warnings
    expect_length(warnings, 1)
    named <- vapply(single_regimes, grepl, logical(1), warnings, fixed = TRUE)
    expect_identical(single_regimes[named], missing[[year]], info = year)
    # Mixed labels are not named.
    expect_no_match(warnings, "LUCRO [A-Z]+/")
  }
})

test_that("cnpj_add_regime() does not warn when every single regime is there", {
  # The mixed label is in 2024 only. The companies of `x` have no return.
  con <- local_regime_con(
    lucro = lucro_rows(2024, "55000001", "LUCRO PRESUMIDO/REAL")
  )
  companies <- dplyr::tbl(con, "empresas")
  expect_no_warning(query <- cnpj_add_regime(companies, 2023))
  expect_identical(
    company_values(query, "regime_tributario"),
    c("00012345" = NA_character_, "00067890" = NA)
  )
  expect_no_warning(cnpj_add_regime(companies, 2024))

  # A regime that is in no year is not missing.
  DBI::dbExecute(
    con,
    "DELETE FROM regime_tributario WHERE forma_de_tributacao = 'LUCRO REAL'"
  )
  expect_no_warning(cnpj_add_regime(companies, 2023))
})

test_that("a mixed label does not stand for the regimes it names", {
  con <- local_regime_con(
    lucro = rbind(
      lucro_rows(2022, "51000001", "LUCRO ARBITRADO"),
      lucro_rows(2022, "51000002", "LUCRO PRESUMIDO/REAL"),
      lucro_rows(2022, "51000003", "LUCRO REAL")
    ),
    imunes = imunes_rows(
      2022,
      c("51000004", "51000005"),
      c("IMUNE DE IRPJ", "ISENTO DO IRPJ")
    )
  )
  warnings <- record_regime(dplyr::tbl(con, "empresas"), 2022)$warnings
  expect_length(warnings, 1)
  named <- vapply(single_regimes, grepl, logical(1), warnings, fixed = TRUE)
  expect_identical(single_regimes[named], "LUCRO PRESUMIDO")
})

test_that("cnpj_add_regime() stops for a year without returns", {
  con <- local_regime_build_con()
  message <- error_text(cnpj_add_regime(dplyr::tbl(con, "companies"), 2020))
  for (year in c(2015, 2016, 2023, 2024, 2025)) {
    expect_match(message, paste0("\\b", year, "\\b"))
  }
  # Years between those are not available.
  expect_no_match(message, "2017|2018|2019|2021|2022")
})

test_that("cnpj_add_regime() needs one whole number in `ano`", {
  con <- local_regime_con(
    lucro = lucro_rows(2024, "00012345", "LUCRO PRESUMIDO")
  )
  companies <- dplyr::tbl(con, "empresas")
  for (ano in list(2024, 2024L)) {
    expect_identical(
      company_values(cnpj_add_regime(companies, ano), "regime_tributario"),
      c("00012345" = "LUCRO PRESUMIDO", "00067890" = NA)
    )
  }
  expect_error(cnpj_add_regime(companies), "ano")
  invalid <- list(
    "2024",
    2024.5,
    NA,
    NA_integer_,
    NA_real_,
    Inf,
    TRUE,
    NULL,
    integer(),
    c(2023, 2024)
  )
  for (ano in invalid) {
    message <- error_text(cnpj_add_regime(companies, ano))
    expect_match(message, "`ano`", fixed = TRUE, info = deparse(ano))
    expect_match(message, "whole number", info = deparse(ano))
  }
})

test_that("the helpers name the tables missing from the connection", {
  # The first line of the message names only the tables that are missing. The
  # message also says how to get them.
  expect_missing <- function(code, missing) {
    err <- expect_error(code)
    first_line <- strsplit(conditionMessage(err), "\n")[[1]][[1]]
    ecf_tables <- c("regime_tributario", "imunes_isentas")
    for (table in missing) {
      expect_match(conditionMessage(err), table, fixed = TRUE)
    }
    for (table in setdiff(ecf_tables, missing)) {
      expect_no_match(first_line, table, fixed = TRUE)
    }
    expect_match(conditionMessage(err), "cnpj_build", fixed = TRUE)
    expect_match(conditionMessage(err), "cnpj_connect", fixed = TRUE)
  }

  for (table in c("regime_tributario", "imunes_isentas")) {
    con <- local_regime_con()
    DBI::dbRemoveTable(con, table)
    companies <- dplyr::tbl(con, "empresas")
    expect_missing(cnpj_add_regime(companies, 2024), table)
    # cnpj_add_simples() does not need the ECF tables.
    expect_identical(
      company_values(cnpj_add_simples(companies), "opcao_simples"),
      c("00012345" = "S", "00067890" = NA)
    )
  }

  # cnpj_tbl() opens one table, even when the others are built.
  query <- cnpj_tbl("empresas", dir = local_regime_build())
  withr::defer(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  expect_missing(cnpj_add_simples(query), "simples")
  expect_missing(
    cnpj_add_regime(query, 2024),
    c("regime_tributario", "imunes_isentas")
  )
})

test_that("the missing table hint covers a published build", {
  dir <- local_regime_build()
  local_published_build(dir)
  # A published build has no ECF tables unless `ecf` names the snapshot.
  con <- cnpj_connect("2026-09", base_url = published_url)
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  companies <- dplyr::tbl(con, "estabelecimentos")
  expect_match(error_text(cnpj_add_regime(companies, 2024)), "`ecf`")

  # `simples` is monthly, so `ecf` does not help.
  other <- local_derived_con()
  message <- error_text(cnpj_add_simples(dplyr::tbl(other, "empresas")))
  expect_no_match(message, "`ecf`")
})

test_that("cnpj_add_regime() does not need the simples table", {
  con <- local_regime_con(
    lucro = lucro_rows(2024, "00012345", "LUCRO PRESUMIDO")
  )
  DBI::dbRemoveTable(con, "simples")
  expect_identical(
    company_values(
      cnpj_add_regime(dplyr::tbl(con, "empresas"), 2024),
      "regime_tributario"
    ),
    c("00012345" = "LUCRO PRESUMIDO", "00067890" = NA)
  )
})

test_that("the helpers check the columns of their input", {
  con <- local_regime_con()
  expect_error(cnpj_add_simples(data.frame(cnpj_basico = "1")), "lazy")
  expect_error(cnpj_add_regime(data.frame(cnpj_basico = "1"), 2024), "lazy")

  without_key <- dplyr::tbl(con, "cnaes")
  expect_error(cnpj_add_simples(without_key), "cnpj_basico")
  expect_error(cnpj_add_regime(without_key, 2024), "cnpj_basico")

  companies <- dplyr::tbl(con, "empresas")
  for (column in c("opcao_simples", "opcao_mei")) {
    taken <- dplyr::rename(
      companies,
      dplyr::all_of(stats::setNames("razao_social", column))
    )
    # One of the two columns is not enough to stop.
    other <- setdiff(c("opcao_simples", "opcao_mei"), column)
    expect_identical(
      colnames(cnpj_add_simples(taken)),
      c(colnames(taken), other)
    )
  }
  expect_error(
    cnpj_add_regime(
      dplyr::rename(companies, regime_tributario = "razao_social"),
      2024
    ),
    "regime_tributario"
  )
  # As when a helper runs twice.
  twice <- error_text(cnpj_add_simples(cnpj_add_simples(companies)))
  expect_match(twice, "opcao_simples", fixed = TRUE)
  expect_match(twice, "opcao_mei", fixed = TRUE)
  expect_error(
    companies |> cnpj_add_regime(2023) |> cnpj_add_regime(2024),
    "regime_tributario"
  )
})

test_that("the helpers work on a published build", {
  dir <- local_regime_build()
  local_published_build(dir)
  con <- cnpj_connect("2026-09", base_url = published_url, ecf = "2026-12")
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  result <- dplyr::tbl(con, "estabelecimentos") |>
    dplyr::select("cnpj_basico", "cnpj_ordem") |>
    cnpj_add_simples() |>
    add_regime(2023) |>
    dplyr::collect()
  expect_identical(
    as.data.frame(result),
    data.frame(
      cnpj_basico = "00012345",
      cnpj_ordem = "0001",
      opcao_simples = "S",
      opcao_mei = "N",
      regime_tributario = "ISENTO DO IRPJ; LUCRO PRESUMIDO"
    )
  )
})

# Missing parts, existing columns and lookup codes -----------------------------

# Replaces a lookup table of local_derived_con(). By default, the label of a
# code is the code after the table name, as in "paises 105".
write_lookup <- function(con, table, codigo, descricao = paste(table, codigo)) {
  lookup <- data.frame(codigo = codigo, descricao = descricao)
  DBI::dbWriteTable(con, table, lookup, overwrite = TRUE)
  return(invisible(lookup))
}

# Writes `data` to the connection and returns its lazy table.
write_input <- function(con, data, name = "input") {
  DBI::dbWriteTable(con, name, data, overwrite = TRUE)
  return(dplyr::tbl(con, name))
}

# Collects a lazy table as a data frame, in the order of the columns in `...`.
collect_by <- function(query, ...) {
  rows <- dplyr::collect(dplyr::arrange(query, dplyr::pick(...)))
  return(as.data.frame(rows))
}

# Expects `message` to have each of `words`, and none of `absent`, as a whole
# word. `cnpj` does not match in `cnpj_basico`.
expect_words <- function(message, words, absent = character()) {
  for (word in words) {
    expect_match(message, paste0("\\b", word, "\\b"), perl = TRUE)
  }
  for (word in absent) {
    expect_no_match(message, paste0("\\b", word, "\\b"), perl = TRUE)
  }
  return(invisible(message))
}

test_that("cnpj_add_cnpj() gives NA when a part is missing", {
  con <- local_derived_con()
  parts <- data.frame(
    id = 1:6,
    cnpj_basico = c("00012345", NA, "00012345", "00012345", NA, "00067890"),
    cnpj_ordem = c("0001", "0001", NA, "0001", NA, "0002"),
    cnpj_dv = c("09", "09", "09", NA, NA, "05")
  )
  result <- collect_by(cnpj_add_cnpj(write_input(con, parts)), "id")
  expect_identical(
    result$cnpj,
    c("00012345000109", NA, NA, NA, NA, "00067890000205")
  )
  expect_identical(result[names(parts)], parts)
})

test_that("cnpj_add_cnpj() keeps leading zeros and letters", {
  con <- local_derived_con()
  parts <- data.frame(
    id = 1:3,
    cnpj_basico = c("00000000", "12ABC345", "0A000001"),
    cnpj_ordem = c("0001", "01DE", "0001"),
    cnpj_dv = c("91", "35", "00")
  )
  result <- collect_by(cnpj_add_cnpj(write_input(con, parts)), "id")
  expect_identical(
    result$cnpj,
    c("00000000000191", "12ABC34501DE35", "0A000001000100")
  )
})

test_that("cnpj_add_simples() gives NA to a company without options", {
  con <- local_regime_con()
  # The first company has no value, the second has no opcao_mei, and the third
  # has a missing value next to the others.
  companies <- c("56000001", "56000002", "56000003")
  DBI::dbWriteTable(
    con,
    "simples",
    data.frame(
      cnpj_basico = rep(companies, c(2, 1, 3)),
      opcao_simples = c(NA, NA, "S", "S", NA, "N"),
      opcao_mei = c(NA, NA, NA, NA, "N", NA)
    ),
    overwrite = TRUE
  )
  query <- write_input(con, data.frame(cnpj_basico = companies)) |>
    cnpj_add_simples()
  expect_identical(
    company_values(query, "opcao_simples"),
    c("56000001" = NA, "56000002" = "S", "56000003" = "N; S")
  )
  expect_identical(
    company_values(query, "opcao_mei"),
    c("56000001" = NA, "56000002" = NA, "56000003" = "N")
  )
})

test_that("cnpj_add_cnpj() and cnpj_add_ibge() stop if their column exists", {
  con <- local_derived_con()
  establishments <- dplyr::tbl(con, "estabelecimentos")
  helpers <- list(cnpj = cnpj_add_cnpj, municipio_ibge = cnpj_add_ibge)
  for (column in names(helpers)) {
    helper <- helpers[[column]]
    # The column can come from the user or from an earlier call.
    taken <- dplyr::rename(
      establishments,
      dplyr::all_of(stats::setNames("matriz_filial", column))
    )
    expect_words(error_text(helper(taken)), column)
    expect_words(error_text(helper(helper(establishments))), column)
  }
})

test_that("cnpj_add_labels() stops if every label exists", {
  con <- local_derived_con()
  companies <- dplyr::tbl(con, "empresas")
  labels <- c(
    "natureza_juridica_descricao",
    "qualificacao_responsavel_descricao",
    "porte_empresa_descricao"
  )
  expect_words(error_text(cnpj_add_labels(cnpj_add_labels(companies))), labels)

  # The lookup tables do not matter, because there is no label to add.
  labelled <- dplyr::collect(cnpj_add_labels(companies))
  other <- local_derived_con()
  query <- write_input(other, as.data.frame(labelled))
  write_lookup(other, "naturezas", c("2062", "2062"))
  DBI::dbRemoveTable(other, "qualificacoes")
  expect_words(error_text(cnpj_add_labels(query)), labels)
})

test_that("cnpj_add_labels() adds only the labels that are missing", {
  con <- local_derived_con()
  # The existing labels are not next to their codes, and differ from the ones
  # in the lookup tables and in the RFB layout.
  input <- data.frame(
    pais_descricao = c("mine", NA),
    situacao_cadastral = c("02", "08"),
    pais = c("105", "105"),
    motivo_situacao_cadastral = c("00", "01"),
    id = 1:2,
    situacao_cadastral_descricao = c("open", NA)
  )
  result <- collect_by(cnpj_add_labels(write_input(con, input)), "id")
  expect_identical(
    names(result),
    c(
      "pais_descricao",
      "situacao_cadastral",
      "pais",
      "motivo_situacao_cadastral",
      "motivo_situacao_cadastral_descricao",
      "id",
      "situacao_cadastral_descricao"
    )
  )
  expect_identical(
    result$motivo_situacao_cadastral_descricao,
    c("SEM MOTIVO", "EXTINCAO")
  )
  expect_identical(result[names(input)], input)
})

test_that("cnpj_add_labels() adds company labels after a join", {
  con <- local_derived_con()
  labelled <- dplyr::tbl(con, "estabelecimentos") |>
    cnpj_add_labels()
  joined <- labelled |>
    dplyr::left_join(dplyr::tbl(con, "empresas"), by = "cnpj_basico")
  first <- collect_by(joined, "cnpj_basico", "cnpj_ordem")
  result <- collect_by(cnpj_add_labels(joined), "cnpj_basico", "cnpj_ordem")
  expect_identical(
    names(result),
    c(
      colnames(labelled),
      "razao_social",
      "natureza_juridica",
      "natureza_juridica_descricao",
      "qualificacao_responsavel",
      "qualificacao_responsavel_descricao",
      "porte_empresa",
      "porte_empresa_descricao"
    )
  )
  # The labels of the first call stay.
  expect_identical(result[names(first)], first)
  nature <- "Sociedade Empres\u00e1ria Limitada"
  expect_identical(result$natureza_juridica_descricao, c(nature, nature, NA))
  expect_identical(
    result$porte_empresa_descricao,
    c("MICRO EMPRESA", "MICRO EMPRESA", NA)
  )
})

test_that("cnpj_add_labels() needs only the lookup tables of new labels", {
  con <- local_derived_con()
  labelled <- as.data.frame(dplyr::collect(
    cnpj_add_labels(dplyr::tbl(con, "estabelecimentos"))
  ))
  query <- write_input(con, labelled) |>
    dplyr::left_join(dplyr::tbl(con, "empresas"), by = "cnpj_basico")
  for (table in c("cnaes", "motivos", "municipios", "paises")) {
    DBI::dbRemoveTable(con, table)
  }
  result <- collect_by(cnpj_add_labels(query), "cnpj_basico", "cnpj_ordem")
  expect_identical(
    result$qualificacao_responsavel_descricao,
    c("S\u00f3cio-Administrador", "S\u00f3cio-Administrador", NA)
  )

  # A lookup table that a missing label needs is still required.
  DBI::dbRemoveTable(con, "naturezas")
  expect_words(
    error_text(cnpj_add_labels(query)),
    "naturezas",
    absent = c("cnaes", "motivos", "municipios", "paises")
  )
})

test_that("cnpj_add_simples() adds the option that is missing", {
  con <- local_regime_con()
  options <- list(
    opcao_simples = c("00012345" = "S", "00067890" = NA),
    opcao_mei = c("00012345" = "N", "00067890" = NA)
  )
  for (column in names(options)) {
    other <- setdiff(names(options), column)
    input <- data.frame(
      cnpj_basico = c("00012345", "00067890"),
      existing = c("mine", NA),
      last = c("a", "b")
    )
    names(input)[[2]] <- column
    query <- cnpj_add_simples(write_input(con, input))
    result <- collect_by(query, "cnpj_basico")
    expect_identical(names(result), c(names(input), other))
    expect_identical(result[names(input)], input)
    expect_identical(company_values(query, other), options[[other]])
  }
})

test_that("cnpj_add_labels() says how to get missing lookup tables", {
  con <- local_derived_con()
  DBI::dbRemoveTable(con, "cnaes")
  DBI::dbRemoveTable(con, "paises")
  # `estabelecimentos` does not need this one.
  DBI::dbRemoveTable(con, "naturezas")
  message <- error_text(cnpj_add_labels(dplyr::tbl(con, "estabelecimentos")))
  expect_words(
    message,
    c("cnaes", "paises"),
    absent = c("motivos", "municipios", "naturezas", "qualificacoes")
  )
  expect_words(message, c("cnpj_build", "cnpj_tbl", "cnpj_connect"))
})

test_that("cnpj_add_labels() stops at a repeated lookup code", {
  establishment_lookups <- c("cnaes", "motivos", "municipios", "paises")
  # The rows of the repeated code have different labels, then the same label.
  for (labels in list(c("A", "B", "C"), c("A", "A", "C"))) {
    con <- local_derived_con()
    write_lookup(con, "paises", c("105", "105", "249"), labels)
    expect_words(
      error_text(cnpj_add_labels(dplyr::tbl(con, "estabelecimentos"))),
      c("paises", "105"),
      absent = c("249", setdiff(establishment_lookups, "paises"))
    )
  }
})

test_that("cnpj_add_labels() names every table with repeated codes", {
  con <- local_derived_con()
  write_lookup(con, "cnaes", c("4711301", "6201501", "4711301"))
  write_lookup(con, "paises", c("249", "105", "023", "249", "105", "105"))
  # `estabelecimentos` does not need this one.
  write_lookup(con, "naturezas", c("2062", "2062"))
  expect_words(
    error_text(cnpj_add_labels(dplyr::tbl(con, "estabelecimentos"))),
    c("cnaes", "4711301", "paises", "105", "249"),
    absent = c("6201501", "023", "motivos", "municipios", "naturezas", "2062")
  )
})

test_that("a repeated code stops the labels even if `x` does not have it", {
  con <- local_derived_con()
  write_lookup(con, "motivos", c("00", "01", "77", "77"))
  expect_words(
    error_text(cnpj_add_labels(dplyr::tbl(con, "estabelecimentos"))),
    c("motivos", "77"),
    absent = c("00", "01")
  )
})

test_that("the error shows repeated codes as text", {
  con <- local_derived_con()
  # cli would run the code between braces.
  write_lookup(con, "paises", c("{stop('ran')}", "{stop('ran')}"))
  message <- error_text(cnpj_add_labels(dplyr::tbl(con, "estabelecimentos")))
  expect_match(message, "paises", fixed = TRUE)
  expect_match(message, "{stop('ran')}", fixed = TRUE)
})

test_that("a missing lookup code is not a repeated code", {
  con <- local_derived_con()
  establishments <- dplyr::tbl(con, "estabelecimentos")
  write_lookup(con, "paises", c(NA, "105", NA))
  result <- establishments |>
    dplyr::mutate(pais = dplyr::na_if(.data$pais, "")) |>
    cnpj_add_labels() |>
    collect_by("cnpj_basico", "cnpj_ordem")
  expect_identical(result$pais_descricao, c(NA, "paises 105", NA))

  write_lookup(con, "paises", c(NA, "105", NA, "105"))
  expect_words(
    error_text(cnpj_add_labels(establishments)),
    c("paises", "105"),
    absent = c("NA", "NULL")
  )
})

test_that("a repeated code in a lookup table without use gives no error", {
  con <- local_derived_con()
  # No column of `estabelecimentos` uses these tables.
  write_lookup(con, "naturezas", c("2062", "2062"))
  write_lookup(con, "qualificacoes", c("49", "49"))
  result <- dplyr::tbl(con, "estabelecimentos") |>
    cnpj_add_labels() |>
    collect_by("cnpj_basico", "cnpj_ordem")
  expect_identical(result$cnpj_ordem, c("0001", "0002", "0001"))
  expect_identical(result$pais_descricao, c(NA, "BRASIL", NA))
})

test_that("a repeated code gives no error if the label exists", {
  con <- local_derived_con()
  write_lookup(con, "naturezas", c("2062", "2062"))
  companies <- dplyr::tbl(con, "empresas") |>
    dplyr::mutate(natureza_juridica_descricao = "mine")
  result <- collect_by(cnpj_add_labels(companies), "cnpj_basico")
  expect_identical(result$cnpj_basico, c("00012345", "00067890"))
  expect_identical(result$natureza_juridica_descricao, c("mine", "mine"))
  expect_identical(result$porte_empresa_descricao, c("MICRO EMPRESA", NA))

  # Another missing label uses the same table as an existing one.
  write_lookup(con, "naturezas", "2062")
  write_lookup(con, "qualificacoes", c("49", "50", "49"))
  partners <- dplyr::tbl(con, "empresas") |>
    dplyr::mutate(
      qualificacao_responsavel_descricao = "mine",
      qualificacao_socio = "50"
    )
  expect_words(
    error_text(cnpj_add_labels(partners)),
    c("qualificacoes", "49"),
    absent = "50"
  )
})

test_that("cnpj_add_labels() keeps the rows of `x` and stays lazy", {
  con <- local_derived_con()
  # Identical rows, and codes without a label.
  input <- data.frame(
    situacao_cadastral = c("02", "02", "02", "99", NA),
    municipio = c("7107", "7107", "7107", "0000", NA)
  )
  query <- cnpj_add_labels(write_input(con, input))
  expect_s3_class(query, "tbl_sql")
  result <- collect_by(query, "situacao_cadastral")
  expect_identical(result$situacao_cadastral, input$situacao_cadastral)
  expect_identical(result$municipio_descricao, rep(c("SAO PAULO", NA), 3:2))

  # A change of the table after the call appears in the result.
  DBI::dbExecute(con, "DELETE FROM input WHERE situacao_cadastral = '02'")
  result <- collect_by(query, "situacao_cadastral")
  expect_identical(result$situacao_cadastral, c("99", NA))
})

test_that("short country codes get the label of the padded code", {
  con <- local_derived_con()
  # "010" is what a four-digit code would become if it were cut.
  write_lookup(con, "paises", c("000", "005", "010", "023", "069", "105"))
  expected <- c(
    "23" = "paises 023",
    "69" = "paises 069",
    "5" = "paises 005",
    "05" = "paises 005",
    # Not in the lookup table, padded or not.
    "42" = NA,
    "7" = NA,
    # No country.
    " " = NA,
    "0" = NA,
    "00" = NA,
    # Three digits, as in the lookup table.
    "000" = "paises 000",
    "005" = "paises 005",
    "105" = "paises 105",
    "999" = NA,
    # Four digits.
    "0105" = NA
  )
  codes <- names(expected)
  codes[codes == " "] <- ""
  input <- data.frame(
    id = seq_len(length(codes) + 1L),
    pais = c(codes, NA),
    uf = "SP"
  )
  result <- collect_by(cnpj_add_labels(write_input(con, input)), "id")
  # The source values stay, and there is no other new column.
  expect_identical(names(result), c("id", "pais", "pais_descricao", "uf"))
  expect_identical(result[names(input)], input)
  expect_identical(result$pais_descricao, c(unname(expected), NA))
})

test_that("numeric country codes keep the rows of `x`", {
  con <- local_derived_con()
  write_lookup(con, "paises", c("000", "005", "023", "105"))
  for (type in c("integer", "double")) {
    input <- data.frame(id = 1:6, pais = c(5, 23, 105, 42, 0, NA))
    storage.mode(input$pais) <- type
    result <- collect_by(cnpj_add_labels(write_input(con, input)), "id")
    expect_identical(result[names(input)], input)
    expect_identical(
      result$pais_descricao,
      c("paises 005", "paises 023", "paises 105", NA, NA, NA),
      info = type
    )
  }
})

test_that("only country codes are padded", {
  con <- local_derived_con()
  lookups <- c(
    motivo_situacao_cadastral = "motivos",
    cnae_fiscal = "cnaes",
    municipio = "municipios",
    natureza_juridica = "naturezas",
    qualificacao_responsavel = "qualificacoes",
    qualificacao_socio = "qualificacoes",
    qualificacao_representante_legal = "qualificacoes"
  )
  for (table in unique(lookups)) {
    write_lookup(con, table, c("02", "002", "0002", "0000002"))
  }
  # The RFB layout has these codes with a zero, as in "02".
  columns <- c(names(lookups), "situacao_cadastral", "porte_empresa")
  codes <- rep(list("2"), length(columns))
  names(codes) <- columns
  codes$porte_empresa <- "1"
  result <- as.data.frame(dplyr::collect(
    cnpj_add_labels(write_input(con, as.data.frame(codes)))
  ))
  expect_identical(nrow(result), 1L)
  for (column in columns) {
    expect_identical(
      result[[paste0(column, "_descricao")]],
      NA_character_,
      info = column
    )
  }
})

test_that("cnpj_estabelecimentos_full() names lookup tables not built", {
  dir <- local_month_dir()
  missing <- c("cnaes", "paises")
  record_build("2026-09", tables = setdiff(all_tables, missing), dir = dir)
  built <- setdiff(cnpj_lookup_tables, missing)

  # "latest" is the default, and the error gives the month.
  message <- error_text(cnpj_estabelecimentos_full(dir = dir))
  expect_words(message, c(missing, "2026-09", "cnpj_build"), absent = built)
  # The user did not give `x`.
  expect_words(message, character(), absent = "x")

  local_published_build(dir)
  message <- error_text(
    cnpj_estabelecimentos_full("2026-09", base_url = published_url)
  )
  # The user cannot build a published month.
  expect_words(
    message,
    c(missing, "2026-09"),
    absent = c(built, "cnpj_build", "x")
  )
})

test_that("cnpj_estabelecimentos_full() names a main table not built", {
  dir <- local_month_dir()
  for (table in c("estabelecimentos", "empresas")) {
    built <- setdiff(c("estabelecimentos", "empresas"), table)
    unlink(file.path(dir, "2026-09", "parquet"), recursive = TRUE)
    # The lookup tables are not built either, but the error is about `table`.
    record_build("2026-09", tables = built, dir = dir)
    expect_words(
      error_text(cnpj_estabelecimentos_full(dir = dir)),
      table,
      absent = c(built, cnpj_lookup_tables)
    )
  }
})

test_that("cnpj_estabelecimentos_full() stops at a repeated lookup code", {
  dir <- local_month_dir()
  replace_month_archive(
    dir,
    "Paises.zip",
    '"023";"Alemanha"\n"105";"Brasil"\n"105";"Brazil"\n'
  )
  record_build("2026-09", tables = all_tables, dir = dir)
  others <- setdiff(cnpj_lookup_tables, "paises")
  expect_words(
    error_text(cnpj_estabelecimentos_full(dir = dir)),
    c("paises", "105"),
    absent = c("023", others)
  )

  local_published_build(dir)
  expect_words(
    error_text(
      cnpj_estabelecimentos_full("2026-09", base_url = published_url)
    ),
    c("paises", "105"),
    absent = c("023", others)
  )
})

# Helpers on cnpj_estabelecimentos_full() ---------------------------------------

open_full <- function(..., env = parent.frame()) {
  query <- cnpj_estabelecimentos_full(...)
  withr::defer(
    DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE),
    envir = env
  )
  return(query)
}

# Changes the rows of `table` in the manifest of a month or snapshot.
edit_manifest <- function(period_dir, table, edit) {
  path <- file.path(period_dir, "parquet", "manifest.csv")
  manifest <- utils::read.csv(path)
  utils::write.csv(
    edit(manifest, manifest$table == table),
    path,
    row.names = FALSE
  )
  return(invisible(path))
}

mark_incomplete <- function(manifest, rows) {
  manifest$table_complete[rows] <- FALSE
  return(manifest)
}

drop_rows <- function(manifest, rows) manifest[!rows, ]

test_that("Simples and the tax regime are added to the full table", {
  dir <- local_regime_build()
  con <- cnpj_connect("2026-09", dir = dir)
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  expected <- dplyr::tbl(con, "estabelecimentos") |>
    cnpj_add_simples() |>
    add_regime(2023) |>
    dplyr::select("opcao_simples", "opcao_mei", "regime_tributario") |>
    dplyr::collect()
  expect_false(anyNA(expected))
  # The same table, made from the separate helpers.
  joined <- dplyr::tbl(con, "estabelecimentos") |>
    dplyr::left_join(dplyr::tbl(con, "empresas"), by = "cnpj_basico") |>
    cnpj_add_cnpj() |>
    cnpj_add_ibge() |>
    cnpj_add_labels() |>
    dplyr::collect()

  local_published_build(dir)
  queries <- list(
    local = open_full("2026-09", dir = dir),
    snapshot = open_full("2026-09", dir = dir, ecf = "2026-12"),
    published = open_full(
      "2026-09",
      base_url = published_url,
      ecf = "2026-12"
    )
  )
  for (case in names(queries)) {
    full <- dplyr::collect(queries[[case]])
    expect_identical(full, joined, info = case)
    result <- queries[[case]] |>
      cnpj_add_simples() |>
      add_regime(2023) |>
      dplyr::collect()
    expect_identical(result[names(expected)], expected, info = case)
    expect_identical(result[names(full)], full, info = case)
    expect_false(any(names(expected) %in% names(full)), info = case)
  }
})

test_that("the full table does not need Simples or the ECF tables", {
  for (edit in list(drop_rows, mark_incomplete)) {
    dir <- local_regime_build()
    edit_manifest(file.path(dir, "2026-09"), "simples", edit)
    edit_manifest(file.path(dir, "ecf", "2026-12"), "imunes_isentas", edit)
    expect_no_warning(query <- open_full(dir = dir))
    expect_identical(nrow(dplyr::collect(query)), 1L)
    message <- error_text(cnpj_add_simples(query))
    expect_match(message, "simples", fixed = TRUE)
    expect_match(message, "cnpj_estabelecimentos_full", fixed = TRUE)
    expect_match(error_text(cnpj_add_regime(query, 2024)), "imunes_isentas")
  }

  # No snapshot at all.
  unlink(file.path(dir, "ecf"), recursive = TRUE)
  expect_no_warning(query <- open_full(dir = dir))
  expect_identical(nrow(dplyr::collect(query)), 1L)
  expect_error(open_full(dir = dir, ecf = "2026-12"), "manifest")
  expect_error(open_full(dir = dir, ecf = "latest"), "snapshot")
})

test_that("a published full table opens the ECF tables only with `ecf`", {
  dir <- local_regime_build()
  local_published_build(dir)
  query <- open_full("2026-09", base_url = published_url)
  expect_identical(dplyr::pull(cnpj_add_simples(query), "opcao_simples"), "S")
  message <- error_text(cnpj_add_regime(query, 2024))
  expect_match(message, "`ecf`", fixed = TRUE)
})

test_that("damaged Simples or ECF files do not stop the full table", {
  damage <- list(
    "ecf manifest" = function(dir) {
      writeLines("damaged", file.path(dir, "ecf/2026-12/parquet/manifest.csv"))
    },
    "ecf file" = function(dir) {
      files <- list.files(
        file.path(dir, "ecf/2026-12/parquet/regime_tributario"),
        full.names = TRUE
      )
      writeLines("damaged", files[[1]])
    },
    "simples file" = function(dir) {
      files <- list.files(
        file.path(dir, "2026-09/parquet/simples"),
        full.names = TRUE
      )
      writeLines("damaged", files[[1]])
    }
  )
  for (case in names(damage)) {
    dir <- local_regime_build()
    damage[[case]](dir)
    warning <- expect_warning(query <- open_full(dir = dir), info = case)
    message <- conditionMessage(warning)
    expect_match(message, "Left out", fixed = TRUE, info = case)
    expect_match(message, "cnpj_build", fixed = TRUE, info = case)
    # The SQL of the package means nothing to a user.
    expect_no_match(message, "CREATE VIEW", fixed = TRUE, info = case)
    # The warning names the tables that are not on the connection, and no other.
    tables <- c("simples", "regime_tributario", "imunes_isentas")
    opened <- tables %in% DBI::dbListTables(dbplyr::remote_con(query))
    named <- vapply(
      paste0("\"", tables, "\""),
      grepl,
      logical(1),
      x = strsplit(message, "\n")[[1]][[1]],
      fixed = TRUE
    )
    expect_identical(unname(named), !opened, info = case)
    expect_identical(nrow(dplyr::collect(query)), 1L, info = case)
    if (case != "simples file") {
      expect_error(open_full(dir = dir, ecf = "2026-12"), info = case)
    }
  }
})
