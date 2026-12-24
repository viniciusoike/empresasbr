cnpj_root <- "https://arquivos.receitafederal.gov.br/public.php/webdav/"
cnpj_tables <- c(
  "empresas",
  "estabelecimentos",
  "socios",
  "cnaes",
  "motivos",
  "municipios",
  "naturezas",
  "paises",
  "qualificacoes",
  "simples"
)

is_string <- function(x) {
  return(is.character(x) && length(x) == 1L && !is.na(x) && nzchar(x))
}

# A non-monthly source, used to test the URL builder without a month segment.
local_static_source <- function(env = parent.frame()) {
  entry <- list(
    path = "Dados/Outros/",
    monthly = FALSE,
    file_patterns = c(outros = "^Outros[.]zip$"),
    encoding = "UTF-8",
    delimiter = ";",
    layout_url = "https://example.com/layout.pdf"
  )
  local_mocked_bindings(
    cnpj_source_config = function(source = "cnpj") {
      if (identical(source, "outros")) {
        return(entry)
      }
      cli::cli_abort("Unknown source.", class = "empresasbr_unknown_source")
    },
    .env = env
  )
  return(entry)
}

test_that("the source configuration holds the shared root and token", {
  expect_type(empresasbr_source, "list")
  expect_true(all(
    c("root", "share_token", "month_pattern", "sources") %in%
      names(empresasbr_source)
  ))
  expect_true(is_string(empresasbr_source$root))
  expect_match(empresasbr_source$root, "^https://.*/$")
  expect_identical(empresasbr_source$root, cnpj_root)
  expect_true(is_string(empresasbr_source$share_token))
  expect_identical(empresasbr_source$month_pattern, "^[0-9]{4}-[0-9]{2}$")
})

test_that("every source entry has the required fields and types", {
  sources <- empresasbr_source$sources
  expect_type(sources, "list")
  expect_gt(length(sources), 0L)
  expect_false(is.null(names(sources)))
  expect_true(all(nzchar(names(sources))))
  expect_false(anyDuplicated(names(sources)) > 0L)

  required <- c(
    "path",
    "monthly",
    "file_patterns",
    "encoding",
    "delimiter",
    "quote",
    "header",
    "layout_url"
  )
  for (name in names(sources)) {
    entry <- sources[[name]]
    info <- paste("source", name)
    expect_type(entry, "list")
    expect_true(all(required %in% names(entry)), info = info)

    expect_true(is_string(entry$path), info = info)
    expect_match(entry$path, "/$", info = info)
    expect_false(startsWith(entry$path, "/"), info = info)

    expect_true(is.logical(entry$monthly), info = info)
    expect_length(entry$monthly, 1L)
    expect_false(is.na(entry$monthly), info = info)

    expect_type(entry$file_patterns, "character")
    expect_gt(length(entry$file_patterns), 0L)
    expect_false(is.null(names(entry$file_patterns)), info = info)
    expect_true(all(nzchar(names(entry$file_patterns))), info = info)
    expect_false(anyDuplicated(names(entry$file_patterns)) > 0L, info = info)
    expect_false(anyNA(entry$file_patterns), info = info)

    expect_true(is_string(entry$encoding), info = info)
    # One delimiter for the source, or one per table.
    delimiters <- unlist(entry$delimiter)
    expect_type(delimiters, "character")
    expect_identical(unique(nchar(delimiters)), 1L, info = info)
    if (length(delimiters) > 1L) {
      expect_setequal(names(delimiters), names(entry$file_patterns))
    }

    # An empty string means that fields are not quoted.
    expect_type(entry$quote, "character")
    expect_length(entry$quote, 1L)
    expect_true(nchar(entry$quote) %in% 0:1, info = info)
    expect_true(isTRUE(entry$header) || isFALSE(entry$header), info = info)
    expect_true(is_string(entry$layout_url), info = info)
    expect_match(entry$layout_url, "^https://", info = info)
  }
})

test_that("the cnpj entry describes the monthly CNPJ folder", {
  cnpj <- empresasbr_source$sources$cnpj
  expect_identical(cnpj$path, "Dados/Cadastros/CNPJ/")
  expect_true(cnpj$monthly)
  expect_named(cnpj$file_patterns, cnpj_tables)
  expect_identical(cnpj$encoding, "ISO-8859-1")
  expect_identical(cnpj$delimiter, ";")
  expect_identical(cnpj$quote, "\"")
  expect_identical(cnpj$header, FALSE)
  expect_identical(
    cnpj$layout_url,
    "https://www.gov.br/receitafederal/dados/cnpj-metadados.pdf"
  )
})

test_that("the ecf entry describes the ECF folder", {
  ecf <- empresasbr_source$sources$ecf
  expect_identical(ecf$path, "Dados/Obrigacoes_Acessorias/ECF/")
  expect_identical(ecf$monthly, FALSE)
  expect_named(ecf$file_patterns, c("regime_tributario", "imunes_isentas"))
  expect_identical(ecf$encoding, "UTF-8")
  expect_identical(ecf$delimiter[["regime_tributario"]], ",")
  expect_identical(ecf$delimiter[["imunes_isentas"]], "|")
  expect_identical(ecf$quote, "")
  expect_identical(ecf$header, TRUE)
  # The dictionaries are in the same folder as the data.
  expect_identical(ecf$layout_url, ecf_url)
})

test_that("each ecf file pattern matches only the archives of its table", {
  patterns <- empresasbr_source$sources$ecf$file_patterns
  files <- c(
    names(ecf_archives),
    "entidades-imunes-e-isentas.zip",
    "entidades-imunes-e-isentas.zip.part",
    "entidades-imunes-e-isentas_zip",
    "entidades-imunes-e-isentas-dicionario.csv",
    "novas-entidades-imunes-e-isentas.zip",
    "imunes-e-isentas-portaria-319",
    "entidades-regime-tributario-dicionarios",
    "entidades-lucro-real.zip.part",
    "entidades-lucro-real_zip",
    "entidades-lucro-real.csv",
    "entidades-lucro-real-dicionario.csv",
    "entidades-lucro.zip",
    "novas-entidades-lucro-real.zip",
    "renuncia-irpj-csll-ecf.csv"
  )
  archives <- list(
    regime_tributario = names(ecf_archives),
    imunes_isentas = "entidades-imunes-e-isentas.zip"
  )
  expect_setequal(names(patterns), names(archives))
  for (table in names(patterns)) {
    expect_identical(
      files[grepl(patterns[[table]], files)],
      archives[[table]],
      info = table
    )
  }
})

test_that("every table of the schema belongs to one source", {
  schema <- utils::read.csv(system.file("schema.csv", package = "empresasbr"))
  tables <- lapply(
    unname(empresasbr_source$sources),
    function(entry) names(entry$file_patterns)
  )
  expect_identical(anyDuplicated(unlist(tables)), 0L)
  expect_setequal(unlist(tables), unique(schema$table))
})

test_that("the pipeline reads every ECF setting from the configuration", {
  skip_if_not(nzchar(Sys.which("zip")), "zip is not installed")
  skip_if_not(nzchar(Sys.which("unzip")), "unzip is not installed")
  source <- empresasbr_source
  source$sources$ecf$path <- "Dados/Nova/Pasta/"
  source$sources$ecf$file_patterns <- c(
    regime_tributario = "^entidades-regimes[.]zip$"
  )
  source$sources$ecf$encoding <- "ISO-8859-1"
  source$sources$ecf$delimiter <- c(regime_tributario = "|")
  source$sources$ecf$quote <- "'"
  source$sources$ecf$header <- FALSE
  local_mocked_bindings(empresasbr_source = source)

  server <- local_source_server()
  csv_dir <- withr::local_tempdir()
  csv <- file.path(csv_dir, "Regimes.csv")
  # The label is "L|É" in ISO-8859-1.
  writeBin(
    c(
      charToRaw("2024|11.000.011/0001-00|0|'L|"),
      as.raw(0xc9),
      charToRaw("'|1\n")
    ),
    csv
  )
  zip <- file.path(csv_dir, "entidades-regimes.zip")
  utils::zip(zip, csv, flags = "-jq0")
  serve_file(
    server,
    "Dados/Nova/Pasta",
    basename(zip),
    file_bytes(zip),
    "2026-12-08 14:20:30"
  )

  dir <- withr::local_tempdir()
  download_ecf(dir)
  expect_identical(
    server$downloads$url,
    paste0(cnpj_root, "Dados/Nova/Pasta/entidades-regimes.zip")
  )
  build_ecf(dir)
  query <- cnpj_tbl("regime_tributario", dir = dir)
  withr::defer(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  result <- dplyr::collect(query)
  expect_identical(result$ano, 2024L)
  expect_identical(result$cnpj, "11.000.011/0001-00")
  expect_identical(result$forma_de_tributacao, "L|\u00c9")
})

test_that("each cnpj file pattern matches only its own archives", {
  patterns <- empresasbr_source$sources$cnpj$file_patterns
  files <- c(fixture_archives, outros = "Outros.zip", outro = "Empresas.zip")
  for (table in names(patterns)) {
    expect_identical(
      names(files)[grepl(patterns[[table]], files)],
      table,
      info = table
    )
  }
  expect_true(grepl(patterns[["empresas"]], "Empresas12.zip"))
  expect_false(grepl(patterns[["empresas"]], "Empresas0.zip.part"))
  expect_false(any(grepl(
    patterns[["simples"]],
    c("Simples.zip.part", "Simples0.zip", "Simples_zip", "NaoSimples.zip")
  )))
})

test_that("the month pattern accepts YYYY-MM only", {
  pattern <- empresasbr_source$month_pattern
  expect_true(grepl(pattern, "2026-09"))
  expect_false(any(grepl(
    pattern,
    c("2026-9", "202609", "2026-09/", "x2026-09")
  )))
})

test_that("cnpj_source_config() returns a source entry by name", {
  expect_identical(cnpj_source_config(), empresasbr_source$sources$cnpj)
  expect_identical(cnpj_source_config("cnpj"), empresasbr_source$sources$cnpj)
})

test_that("cnpj_source_config() rejects an unknown source", {
  expect_error(
    cnpj_source_config("simples"),
    class = "empresasbr_unknown_source"
  )
  expect_error(cnpj_source_config("CNPJ"), class = "empresasbr_unknown_source")
  expect_error(cnpj_source_config(""), class = "empresasbr_unknown_source")
})

test_that("cnpj_source_url() adds the month for a monthly source", {
  folder <- paste0(cnpj_root, "Dados/Cadastros/CNPJ/")
  expect_identical(
    cnpj_source_url("cnpj", "2026-09", "Empresas0.zip"),
    paste0(folder, "2026-09/Empresas0.zip")
  )
  expect_identical(
    cnpj_source_url(month = "2026-09", file = "Cnaes.zip"),
    paste0(folder, "2026-09/Cnaes.zip")
  )
  expect_identical(
    cnpj_source_url("cnpj", "2026-09"),
    paste0(folder, "2026-09/")
  )
  expect_identical(
    cnpj_source_url("cnpj", "2026-09", c("Empresas1.zip", "Cnaes.zip")),
    paste0(folder, "2026-09/", c("Empresas1.zip", "Cnaes.zip"))
  )
})

test_that("cnpj_source_url() without a month points to the source folder", {
  expect_identical(
    cnpj_source_url("cnpj"),
    paste0(cnpj_root, "Dados/Cadastros/CNPJ/")
  )
  expect_identical(cnpj_source_url(), cnpj_source_url("cnpj"))
})

test_that("cnpj_source_url() has no month segment for a non-monthly source", {
  local_static_source()
  expect_identical(
    cnpj_source_url("outros", file = "Outros.zip"),
    paste0(cnpj_root, "Dados/Outros/Outros.zip")
  )
  expect_identical(
    cnpj_source_url("outros"),
    paste0(cnpj_root, "Dados/Outros/")
  )
})

test_that("cnpj_source_url() rejects an unknown source", {
  expect_error(
    cnpj_source_url("simples", "2026-09", "Simples.zip"),
    class = "empresasbr_unknown_source"
  )
})

test_that("cnpj_source_url() rejects a month for a non-monthly source", {
  local_static_source()
  expect_error(
    cnpj_source_url("outros", "2026-09", "Outros.zip"),
    class = "empresasbr_invalid_month"
  )
})

test_that("cnpj_source_config() rejects malformed source arguments", {
  invalid <- list(
    null = NULL,
    na = NA_character_,
    empty = character(0),
    two = c("cnpj", "cnpj"),
    number = 1
  )
  for (name in names(invalid)) {
    expect_error(
      cnpj_source_config(invalid[[name]]),
      class = "empresasbr_unknown_source",
      info = name
    )
  }
})

test_that("cnpj_source_url() treats an empty file as the folder itself", {
  expect_identical(cnpj_source_url("cnpj", file = ""), cnpj_source_url("cnpj"))
})
