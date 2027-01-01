# These tests read the files that ship with the package, through
# cnpj_example(). They also run on the installed package, where `inst/example`
# is `example`.

example_month <- "2026-11"
example_snapshot <- "2026-12"
example_ecf_tables <- c("regime_tributario", "imunes_isentas")

# The month and the ECF snapshot, as paths in cnpj_example().
example_periods <- c(example_month, file.path("ecf", example_snapshot))

# Legal natures (`natureza_juridica`) that the sample must have.
example_natures <- list(
  "public bodies (1xxx)" = "^1",
  "state-owned companies (2011 or 2038)" = "^(2011|2038)$",
  "corporations (2046 or 2054)" = "^(2046|2054)$",
  "limited companies (2062)" = "^2062$",
  "associations (3999)" = "^3999$"
)

# The columns that hold contact data and the street address.
example_blank_columns <- c(
  "tipo_logradouro",
  "logradouro",
  "numero",
  "complemento",
  "cep",
  "ddd1",
  "telefone1",
  "ddd2",
  "telefone2",
  "ddd_fax",
  "fax",
  "correio_eletronico"
)

example_table <- function(table) {
  return(collect_table(table, dir = cnpj_example()))
}

# Every file and folder, hidden ones too, relative to cnpj_example().
example_files <- function(include_dirs = FALSE) {
  return(list.files(
    cnpj_example(),
    all.files = TRUE,
    recursive = TRUE,
    include.dirs = include_dirs
  ))
}

example_manifest <- function(period) {
  return(utils::read.csv(
    file.path(cnpj_example(), period, "parquet", "manifest.csv"),
    colClasses = c(month = "character", source_crc32 = "character")
  ))
}

example_listing <- function(period) {
  return(utils::read.csv(file.path(cnpj_example(), period, "files.csv")))
}

local_example_con <- function(env = parent.frame()) {
  con <- cnpj_connect(dir = cnpj_example())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE), envir = env)
  return(con)
}

is_blank <- function(x) {
  return(is.na(x) | x == "")
}

# The first eight characters of a CNPJ, with or without punctuation. They can be
# letters since July 2026.
cnpj_root <- function(cnpj) {
  return(substr(gsub("[^0-9A-Z]", "", toupper(cnpj)), 1L, 8L))
}

# Whether the last two digits of a 14-digit CNPJ are its check digits. No CNPJ
# is issued with other check digits.
has_valid_check_digits <- function(cnpj) {
  valid <- vapply(
    strsplit(cnpj, ""),
    function(characters) {
      digits <- as.integer(characters)
      weights <- c(6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2)
      first <- (11 - sum(digits[1:12] * weights[-1]) %% 11) %% 11 %% 10
      second <- (11 - sum(digits[1:13] * weights) %% 11) %% 11 %% 10
      return(digits[[13]] == first && digits[[14]] == second)
    },
    logical(1)
  )
  return(valid)
}

# Fails if any row breaks a rule. The message names the rule and the first
# offenders, which are company roots or file names and never personal data.
expect_no_offenders <- function(offenders, rule) {
  offenders <- unique(as.character(offenders))
  testthat::expect(
    length(offenders) == 0L,
    paste0(
      rule,
      "\nBroken by ",
      length(offenders),
      ": ",
      paste(utils::head(offenders, 5L), collapse = ", ")
    )
  )
  return(invisible(offenders))
}

# Layout and manifests ---------------------------------------------------------

test_that("cnpj_example() returns the example directory of the package", {
  expect_length(formals(cnpj_example), 0)
  expect_true("cnpj_example" %in% getNamespaceExports("empresasbr"))
  path <- cnpj_example()
  expect_type(path, "character")
  expect_length(path, 1)
  expect_true(dir.exists(path))
  expect_identical(
    normalizePath(path),
    normalizePath(system.file("example", package = "empresasbr"))
  )
})

test_that("the example has one month and one ECF snapshot with every table", {
  dir <- cnpj_example()
  expect_setequal(
    list.files(dir, all.files = TRUE, no.. = TRUE),
    c(
      example_month,
      "ecf"
    )
  )
  expect_identical(list.files(file.path(dir, "ecf")), example_snapshot)
  month <- example_manifest(example_periods[[1]])
  snapshot <- example_manifest(example_periods[[2]])
  expect_setequal(month$table, all_tables)
  expect_setequal(snapshot$table, example_ecf_tables)
  expect_identical(unique(month$month), example_month)
  expect_identical(unique(snapshot$month), example_snapshot)
})

test_that("the example has no hidden, leftover or unlisted files", {
  parquet <- lapply(example_periods, function(period) {
    return(file.path(period, "parquet", example_manifest(period)$parquet_file))
  })
  expected <- c(
    file.path(example_periods, "files.csv"),
    file.path(example_periods, "parquet", "manifest.csv"),
    file.path(example_month, "Motivos.zip"),
    unlist(parquet)
  )
  expect_setequal(example_files(), expected)
  # The comparison above does not see empty folders, such as `.tmp`.
  entries <- example_files(include_dirs = TRUE)
  expect_no_offenders(
    entries[startsWith(basename(entries), ".")],
    "The example must have no hidden files or folders."
  )
})

test_that("the manifests match the size, rows and MD5 of every file", {
  con <- DBI::dbConnect(suppressMessages(duckdb::duckdb()))
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  for (period in example_periods) {
    manifest <- example_manifest(period)
    expect_named(manifest, names(cnpj_manifest_columns))
    expect_true(all(manifest$table_complete), info = period)
    expect_true(all(manifest$rows > 0), info = period)
    paths <- file.path(cnpj_example(), period, "parquet", manifest$parquet_file)
    rows <- vapply(
      paths,
      function(path) {
        sql <- paste0(
          "SELECT count(*) AS n FROM read_parquet(",
          DBI::dbQuoteString(con, path),
          ")"
        )
        return(as.numeric(DBI::dbGetQuery(con, sql)$n))
      },
      numeric(1)
    )
    expect_equal(manifest$parquet_bytes, file.size(paths), info = period)
    expect_equal(manifest$rows, unname(rows), info = period)
    expect_identical(manifest$md5, unname(tools::md5sum(paths)), info = period)
  }
})

test_that("files.csv lists the source ZIP of every Parquet file", {
  for (period in example_periods) {
    manifest <- example_manifest(period)
    listing <- example_listing(period)
    listed <- listing[match(manifest$source_file, listing$file), ]
    expect_identical(listed$file, manifest$source_file, info = period)
    expect_identical(listed$table, manifest$table, info = period)
    expect_equal(listed$size, manifest$source_bytes, info = period)
  }
  listing <- example_listing(example_month)
  expect_equal(
    listing$size[listing$file == "Motivos.zip"],
    file.size(file.path(cnpj_example(), example_month, "Motivos.zip"))
  )
})

test_that("the example is small and its paths are short", {
  files <- example_files()
  expect_gt(length(files), 0)
  expect_lt(sum(file.size(file.path(cnpj_example(), files))), 1e6)
  # The paths in the source package, which R CMD build puts in a tar file.
  paths <- file.path("empresasbr", "inst", "example", files)
  expect_no_offenders(
    paths[nchar(paths) > 100],
    "Paths in the source package must have at most 100 characters."
  )
})

test_that("functions that write or delete refuse the example folder", {
  # Without these, a missing check would let cnpj_download() use the network and
  # cnpj_cache_clear() delete the sample.
  local_mocked_bindings(
    cnpj_list_files = function(...) stop("The download was not refused."),
    cnpj_lock = function(...) stop("The build or deletion was not refused.")
  )
  example <- cnpj_example()
  withr::local_dir(dirname(example))
  link <- withr::local_tempfile()
  linked <- suppressWarnings(file.symlink(example, link))
  dangling <- withr::local_tempfile()
  if (linked) {
    file.symlink(file.path(example, "missing"), dangling)
  }
  dirs <- c(
    example,
    basename(example),
    file.path(example, "..", basename(example)),
    file.path(example, example_month),
    file.path(example, "new", "folder"),
    file.path("missing", "..", basename(example)),
    file.path(example, "..", "missing", "..", basename(example), "new"),
    if (linked) c(link, dangling)
  )
  before <- parquet_state(example)
  for (dir in dirs) {
    expect_error(
      cnpj_build(tables = "motivos", dir = dir),
      class = "empresasbr_example_dir",
      info = dir
    )
    expect_error(
      cnpj_download(tables = "motivos", dir = dir),
      class = "empresasbr_example_dir",
      info = dir
    )
    for (what in c("all", "zip")) {
      expect_error(
        cnpj_cache_clear("all", what = what, dir = dir),
        class = "empresasbr_example_dir",
        info = paste(what, dir)
      )
    }
  }
  withr::local_options(empresasbr.cache_dir = example)
  expect_error(
    cnpj_build(tables = "motivos"),
    class = "empresasbr_example_dir"
  )
  expect_error(cnpj_cache_clear("all"), class = "empresasbr_example_dir")
  expect_identical(parquet_state(example), before)
  expect_snapshot(cnpj_build(tables = "motivos"), error = TRUE)
})

test_that("a folder next to the example is not refused", {
  dir <- withr::local_tempdir()
  expect_no_error(cnpj_check_not_example(dir))
  expect_no_error(cnpj_check_not_example(paste0(cnpj_example(), "-copy")))
})

# Rows of the sample -----------------------------------------------------------

test_that("the sample has the planned size and kinds of companies", {
  empresas <- example_table("empresas")
  estabelecimentos <- example_table("estabelecimentos")
  expect_gte(nrow(empresas), 300)
  expect_lte(nrow(empresas), 600)
  expect_gte(nrow(estabelecimentos), 800)
  expect_lte(nrow(estabelecimentos), 2000)
  expect_identical(anyDuplicated(empresas$cnpj_basico), 0L)
  for (kind in names(example_natures)) {
    expect_true(
      any(grepl(example_natures[[kind]], empresas$natureza_juridica)),
      info = paste("The sample must have", kind)
    )
  }
  # The help pages filter on these states.
  active <- estabelecimentos$situacao_cadastral == "02"
  expect_true("SP" %in% estabelecimentos$uf[active])
  expect_true("AC" %in% estabelecimentos$uf[active])
})

test_that("limited companies cover Simples and the tax regimes", {
  empresas <- example_table("empresas")
  simples <- example_table("simples")
  regimes <- example_table("regime_tributario")
  limited <- empresas$cnpj_basico[empresas$natureza_juridica == "2062"]
  in_simples <- simples$cnpj_basico[simples$opcao_simples == "S"]
  expect_true(
    any(limited %in% in_simples),
    info = "Some limited companies must be in Simples."
  )
  expect_false(
    all(limited %in% simples$cnpj_basico),
    info = "Some limited companies must have no row in `simples`."
  )
  expect_true(
    any(limited %in% cnpj_root(regimes$cnpj)),
    info = "Some limited companies must have a row in `regime_tributario`."
  )
})

test_that("the lookup tables are not reduced to the codes of the sample", {
  empresas <- example_table("empresas")
  estabelecimentos <- example_table("estabelecimentos")
  socios <- example_table("socios")
  used <- list(
    cnaes = c(
      estabelecimentos$cnae_fiscal,
      unlist(strsplit(estabelecimentos$cnae_fiscal_secundaria, ","))
    ),
    motivos = estabelecimentos$motivo_situacao_cadastral,
    municipios = estabelecimentos$municipio,
    naturezas = empresas$natureza_juridica,
    paises = c(estabelecimentos$pais, socios$pais),
    qualificacoes = c(
      empresas$qualificacao_responsavel,
      socios$qualificacao_socio,
      socios$qualificacao_representante_legal
    )
  )
  expect_setequal(names(used), cnpj_lookup_tables)
  for (table in names(used)) {
    codes <- example_table(table)$codigo
    expect_false(
      all(codes %in% used[[table]]),
      info = paste0("`", table, "` must be complete, not only the codes used.")
    )
    expect_identical(anyDuplicated(codes), 0L, info = table)
  }
  # Brazil has more than 5,500 municipalities.
  expect_gt(nrow(example_table("municipios")), 5500)
  # The sample has no individual entrepreneurs, but the lookup table does.
  expect_true("2135" %in% example_table("naturezas")$codigo)
})

# Queries ----------------------------------------------------------------------

test_that("cnpj_connect() opens every table of the example", {
  expect_no_warning(con <- local_example_con())
  expect_setequal(DBI::dbListTables(con), names(cnpj_keys))
  for (table in names(cnpj_keys)) {
    rows <- dplyr::collect(utils::head(dplyr::tbl(con, table), 1L))
    expect_identical(nrow(rows), 1L, info = table)
  }
})

test_that("cnpj_tbl() reads every table of the example", {
  for (table in names(cnpj_keys)) {
    result <- example_table(table)
    expect_gt(nrow(result), 0)
    expect_named(result, cnpj_schema(table)$column)
  }
})

test_that("cnpj_duplicates() returns a company with two regimes in a year", {
  query <- cnpj_duplicates("regime_tributario", dir = cnpj_example())
  withr::defer(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  result <- dplyr::collect(query)
  expect_gt(nrow(result), 0)
  regimes <- tapply(
    result$forma_de_tributacao,
    paste(result$ano, result$cnpj, result$cnpj_da_scp),
    function(labels) length(unique(labels))
  )
  expect_true(
    any(regimes > 1),
    info = "One key must have two different values of `forma_de_tributacao`."
  )
})

test_that("cnpj_estabelecimentos_full() returns every establishment", {
  query <- cnpj_estabelecimentos_full(dir = cnpj_example())
  withr::defer(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  result <- dplyr::collect(query)
  expect_identical(nrow(result), nrow(example_table("estabelecimentos")))
  expect_false(anyNA(result$razao_social))
  # The filter of the example in the help page.
  shown <- result[result$uf == "SP" & result$situacao_cadastral == "02", ]
  expect_gt(nrow(shown), 0)
  expect_match(shown$cnpj, "^[0-9]{14}$")
  expect_false(all(is.na(shown$cnae_fiscal_descricao)))
  expect_false(all(is.na(shown$municipio_ibge)))
})

test_that("the CNPJ, IBGE and label helpers add values", {
  con <- local_example_con()
  estabelecimentos <- dplyr::tbl(con, "estabelecimentos")
  cnpj <- dplyr::collect(cnpj_add_cnpj(estabelecimentos))$cnpj
  expect_match(cnpj, "^[0-9]{14}$")
  expect_identical(anyDuplicated(cnpj), 0L)
  ibge <- dplyr::collect(cnpj_add_ibge(estabelecimentos))$municipio_ibge
  expect_true(any(grepl("^[0-9]{7}$", ibge)))

  # `pais` is left out, because it is empty for companies in Brazil.
  labelled <- list(
    empresas = c(
      "natureza_juridica",
      "qualificacao_responsavel",
      "porte_empresa"
    ),
    estabelecimentos = c(
      "matriz_filial",
      "situacao_cadastral",
      "motivo_situacao_cadastral",
      "cnae_fiscal",
      "municipio"
    ),
    socios = c("qualificacao_socio", "qualificacao_representante_legal")
  )
  for (table in names(labelled)) {
    result <- dplyr::collect(cnpj_add_labels(dplyr::tbl(con, table)))
    for (column in labelled[[table]]) {
      expect_false(
        all(is.na(result[[paste0(column, "_descricao")]])),
        info = paste0("`", column, "` of `", table, "` must have labels.")
      )
    }
  }
})

test_that("cnpj_cnaes_secundarias() returns rows for Acre", {
  con <- local_example_con()
  result <- dplyr::tbl(con, "estabelecimentos") |>
    dplyr::filter(.data$uf == "AC") |>
    cnpj_cnaes_secundarias() |>
    dplyr::collect()
  expect_gt(nrow(result), 0)
  expect_match(result$cnae_secundaria, "^[0-9]{7}$")
})

test_that("cnpj_add_simples() gives values and NA", {
  con <- local_example_con()
  result <- dplyr::tbl(con, "empresas") |>
    cnpj_add_simples() |>
    dplyr::collect()
  expect_identical(nrow(result), nrow(example_table("empresas")))
  expect_setequal(result$opcao_simples, c("S", "N", NA))
  # The privacy rules leave out every MEI, so `S` never appears.
  expect_setequal(result$opcao_mei, c("N", NA))
})

test_that("cnpj_add_regime() gives values and NA for 2024", {
  con <- local_example_con()
  # The year of the example in the help page. A warning means that the sample
  # has a regime in other years only.
  expect_no_warning(
    query <- cnpj_add_regime(dplyr::tbl(con, "empresas"), 2024)
  )
  result <- dplyr::collect(query)
  expect_identical(nrow(result), nrow(example_table("empresas")))
  expect_true(anyNA(result$regime_tributario))
  expect_gt(length(unique(stats::na.omit(result$regime_tributario))), 1)
})

test_that("queries leave the example directory unchanged", {
  before <- parquet_state(cnpj_example())
  expect_gt(nrow(before), 0)
  con <- cnpj_connect(dir = cnpj_example())
  dplyr::tbl(con, "estabelecimentos") |>
    cnpj_add_cnpj() |>
    cnpj_add_ibge() |>
    cnpj_add_labels() |>
    cnpj_add_simples() |>
    cnpj_add_regime(2024) |>
    dplyr::collect()
  dplyr::tbl(con, "estabelecimentos") |>
    cnpj_cnaes_secundarias() |>
    dplyr::collect()
  DBI::dbDisconnect(con, shutdown = TRUE)
  queries <- list(
    cnpj_tbl("empresas", dir = cnpj_example()),
    cnpj_duplicates("regime_tributario", dir = cnpj_example()),
    cnpj_estabelecimentos_full(dir = cnpj_example())
  )
  for (query in queries) {
    dplyr::collect(query)
    DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE)
  }
  expect_identical(parquet_state(cnpj_example()), before)
})

test_that("cnpj_build() works on a copy of Motivos.zip and files.csv", {
  skip_if_not(nzchar(Sys.which("unzip")), "unzip is not installed")
  dir <- withr::local_tempdir()
  month_dir <- file.path(dir, example_month)
  dir.create(month_dir)
  copied <- file.copy(
    file.path(cnpj_example(), example_month, c("Motivos.zip", "files.csv")),
    month_dir
  )
  expect_identical(copied, c(TRUE, TRUE))
  built <- record_build(tables = "motivos", dir = dir)
  expect_length(built$warnings, 0)

  # DuckDB versions can write different bytes, so compare the rows and not the
  # checksum of the Parquet file.
  shipped <- example_manifest(example_month)
  shipped <- shipped[shipped$table == "motivos", ]
  columns <- c("month", "source_file", "source_crc32", "parquet_file")
  expect_identical(
    as.list(built$manifest[columns]),
    as.list(shipped[columns])
  )
  expect_equal(built$manifest$rows, shipped$rows)
  expect_identical(
    collect_table("motivos", dir = dir),
    example_table("motivos")
  )
})

# Privacy ----------------------------------------------------------------------

# The files show most of the privacy rules, and the tests below check them. They
# cannot show that a company shared no word with its real partners, because the
# real names do not ship. data-raw/example-data.R has to check that before it
# replaces the names.

test_that("the sample has no natural persons or individual entrepreneurs", {
  personal <- "^(2135|4[0-9]{3})$"
  empresas <- example_table("empresas")
  imunes <- example_table("imunes_isentas")
  expect_match(empresas$natureza_juridica, "^[0-9]{4}$")
  expect_no_offenders(
    empresas$cnpj_basico[grepl(personal, empresas$natureza_juridica)],
    "`empresas` must have no legal nature 2135 or 4xxx."
  )
  expect_no_offenders(
    imunes$cnpj[grepl(personal, imunes$cod_nat)],
    "`imunes_isentas` must have no legal nature 2135 or 4xxx."
  )
})

test_that("no company is or was a MEI", {
  simples <- example_table("simples")
  expect_no_offenders(
    simples$cnpj_basico[!simples$opcao_mei %in% "N"],
    "`opcao_mei` must be N in every row of `simples`."
  )
  expect_no_offenders(
    simples$cnpj_basico[
      !is.na(simples$data_opcao_mei) | !is.na(simples$data_exclusao_mei)
    ],
    "The MEI dates must be empty, because a former MEI was a natural person."
  )
})

test_that("no name holds a CPF or starts with the root of a CNPJ", {
  empresas <- example_table("empresas")
  estabelecimentos <- example_table("estabelecimentos")
  imunes <- example_table("imunes_isentas")
  names <- c(
    empresas$razao_social,
    estabelecimentos$nome_fantasia,
    imunes$razao_social
  )
  roots <- c(
    empresas$cnpj_basico,
    estabelecimentos$cnpj_basico,
    cnpj_root(imunes$cnpj)
  )
  # Individual entrepreneurs have names such as `NOME 12345678901` and
  # `12.345.678 NOME`.
  cpf <- "(^|[^0-9])[0-9]{3}[.]?[0-9]{3}[.]?[0-9]{3}-?[0-9]{2}([^0-9]|$)"
  root <- "^[0-9]{2}[.]?[0-9]{3}[.]?[0-9]{3} "
  expect_no_offenders(
    roots[grepl(cpf, names) | grepl(root, names)],
    "Company and trade names must not hold a CPF or start with a CNPJ root."
  )
})

test_that("every row belongs to a company in `empresas`", {
  # The rules for companies are checked on `empresas`, so a company that is only
  # in another table would escape them.
  roots <- example_table("empresas")$cnpj_basico
  for (table in c("estabelecimentos", "socios", "simples")) {
    expect_no_offenders(
      setdiff(example_table(table)$cnpj_basico, roots),
      paste0("Every company in `", table, "` must be in `empresas`.")
    )
  }
  for (table in example_ecf_tables) {
    expect_no_offenders(
      setdiff(cnpj_root(example_table(table)$cnpj), roots),
      paste0("Every company in `", table, "` must be in `empresas`.")
    )
  }
})

test_that("the ECF tables have no returns of silent partnerships", {
  # The code of an SCP can be the CNPJ of a company that is not in the sample.
  regimes <- example_table("regime_tributario")
  imunes <- example_table("imunes_isentas")
  expect_no_offenders(
    regimes$cnpj[!regimes$cnpj_da_scp %in% "0"],
    "`cnpj_da_scp` must be 0 in every row of `regime_tributario`."
  )
  expect_no_offenders(
    imunes$cnpj[!imunes$cod_scp %in% "0"],
    "`cod_scp` must be 0 in every row of `imunes_isentas`."
  )
})

test_that("every limited company has partners", {
  empresas <- example_table("empresas")
  limited <- empresas$cnpj_basico[empresas$natureza_juridica == "2062"]
  expect_no_offenders(
    setdiff(limited, example_table("socios")$cnpj_basico),
    "Every company with legal nature 2062 must have a row in `socios`."
  )
})

test_that("contact data and street addresses are blank", {
  estabelecimentos <- example_table("estabelecimentos")
  for (column in example_blank_columns) {
    expect_no_offenders(
      estabelecimentos$cnpj_basico[!is_blank(estabelecimentos[[column]])],
      paste0("`", column, "` must be empty or NA in every row.")
    )
  }
})

test_that("the names in `socios` are visibly invented", {
  # A fixed text and a number cannot be the name of a person. With invented
  # first and last names, this test could not tell them from real ones.
  socios <- example_table("socios")
  expect_no_offenders(
    socios$cnpj_basico[!grepl("^SOCIO FICTICIO [0-9]+$", socios$nome_socio)],
    "`nome_socio` must be `SOCIO FICTICIO` and a number."
  )
  representative <- socios$nome_representante
  expect_no_offenders(
    socios$cnpj_basico[
      !is_blank(representative) &
        !grepl("^REPRESENTANTE FICTICIO [0-9]+$", representative)
    ],
    "`nome_representante` must be blank, or `REPRESENTANTE FICTICIO` and a number."
  )
})

test_that("the documents in `socios` cannot belong to anyone", {
  # The source shows the six middle digits of a CPF, as in `***123456**`. Any
  # six digits fit the CPF of up to a thousand people, so invented CPFs have six
  # letters there. Invented CNPJs have wrong check digits.
  masked <- "^[*]{3}[A-Z]{6}[*]{2}$"
  socios <- example_table("socios")
  document <- socios$cnpj_cpf_socio
  is_cnpj <- grepl("^[0-9]{14}$", document)
  expect_no_offenders(
    socios$cnpj_basico[
      !is_blank(document) & !grepl(masked, document) & !is_cnpj
    ],
    "`cnpj_cpf_socio` must be blank, `***` + six letters A-Z + `**`, or 14 digits."
  )
  expect_no_offenders(
    socios$cnpj_basico[is_cnpj][has_valid_check_digits(document[is_cnpj])],
    "A `cnpj_cpf_socio` with 14 digits must have wrong check digits."
  )
  roots <- example_table("empresas")$cnpj_basico
  expect_no_offenders(
    socios$cnpj_basico[is_cnpj & cnpj_root(document) %in% roots],
    "A `cnpj_cpf_socio` with 14 digits must not start with the root of a company in the sample."
  )

  # The source writes `***000000**` in rows without a representative.
  representative <- socios$representante_legal
  no_one <- is_blank(representative) |
    (representative %in% "***000000**" & is_blank(socios$nome_representante))
  expect_no_offenders(
    socios$cnpj_basico[!no_one & !grepl(masked, representative)],
    "`representante_legal` must be blank, `***` + six letters A-Z + `**`, or `***000000**` in rows without `nome_representante`."
  )
})

test_that("the check of CNPJ digits accepts real CNPJs only", {
  # The CNPJ of Banco do Brasil, a public example, and the same one with other
  # check digits.
  expect_true(has_valid_check_digits("00000000000191"))
  expect_false(has_valid_check_digits("00000000000192"))
  expect_false(has_valid_check_digits("00000000000181"))
})

test_that("the root of a CNPJ can have letters", {
  expect_identical(cnpj_root("12.ABC.345/01DE-35"), "12ABC345")
  expect_identical(cnpj_root("12abc34501de35"), "12ABC345")
  expect_identical(cnpj_root("00.000.000/0001-91"), "00000000")
})
