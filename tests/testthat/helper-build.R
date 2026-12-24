# In the order of the test listing. Simples.zip is not last, as in the source,
# so that listing order differs from the order of the source configuration.
fixture_archives <- c(
  empresas = "Empresas0.zip",
  estabelecimentos = "Estabelecimentos0.zip",
  simples = "Simples.zip",
  socios = "Socios0.zip",
  cnaes = "Cnaes.zip",
  motivos = "Motivos.zip",
  municipios = "Municipios.zip",
  naturezas = "Naturezas.zip",
  paises = "Paises.zip",
  qualificacoes = "Qualificacoes.zip"
)

# Builds a download directory for one month from the CSV fixtures: one ZIP per
# table plus the files.csv listing that cnpj_download() writes. The listing also
# has a file outside the package's tables, which is not downloaded. With
# `legacy_listing = TRUE`, that file is Simples.zip, as in the months
# downloaded with version 0.1.0.
local_month_dir <- function(
  month = "2026-09",
  extra = character(),
  legacy_listing = FALSE,
  env = parent.frame()
) {
  testthat::skip_if_not(nzchar(Sys.which("zip")), "zip is not installed")
  testthat::skip_if_not(nzchar(Sys.which("unzip")), "unzip is not installed")
  dir <- withr::local_tempdir(.local_envir = env)
  month_dir <- file.path(dir, month)
  dir.create(month_dir)
  archives <- c(fixture_archives, extra)
  unmapped <- "Outros.zip"
  if (legacy_listing) {
    archives <- archives[names(archives) != "simples"]
    unmapped <- "Simples.zip"
  }
  tables <- names(archives)
  for (i in seq_along(archives)) {
    if (tables[[i]] == "simples") {
      file.copy(local_simples_zip(), file.path(month_dir, archives[[i]]))
      next
    }
    csv <- file.path(tempdir(), paste0("K3241.", toupper(tables[[i]])))
    file.copy(
      test_path("fixtures", paste0(tables[[i]], ".csv")),
      csv,
      overwrite = TRUE
    )
    utils::zip(file.path(month_dir, archives[[i]]), csv, flags = "-jq0")
    unlink(csv)
  }
  listing <- data.frame(
    table = c(tables, NA),
    file = c(unname(archives), unmapped),
    size = c(file.size(file.path(month_dir, archives)), 100)
  )
  utils::write.csv(
    listing,
    file.path(month_dir, "files.csv"),
    row.names = FALSE
  )
  return(dir)
}

# Builds Simples.zip from the CSV fixture, with an inner file name like the
# source's. The bytes are rewritten with LF line endings, as in the source,
# because a Windows checkout may convert the fixture to CRLF.
local_simples_zip <- function(env = parent.frame()) {
  testthat::skip_if_not(nzchar(Sys.which("zip")), "zip is not installed")
  testthat::skip_if_not(nzchar(Sys.which("unzip")), "unzip is not installed")
  dir <- withr::local_tempdir(.local_envir = env)
  rows <- readLines(test_path("fixtures", "simples.csv"))
  csv <- file.path(dir, "F.K03200$W.SIMPLES.CSV.D61114")
  writeBin(charToRaw(paste0(rows, "\n", collapse = "")), csv)
  zip <- file.path(dir, "Simples.zip")
  utils::zip(zip, csv, flags = "-jq0")
  return(zip)
}

hide_dir <- function(dir) {
  normalized <- gsub("\\", "/", dir, fixed = TRUE)
  return(function(x) {
    x <- gsub(dir, "<dir>", x, fixed = TRUE)
    return(gsub(normalized, "<dir>", x, fixed = TRUE))
  })
}

replace_month_archive <- function(dir, archive, text) {
  month_dir <- file.path(dir, "2026-09")
  csv <- file.path(withr::local_tempdir(), "fixture.csv")
  writeBin(charToRaw(text), csv)
  zip <- file.path(month_dir, archive)
  unlink(zip)
  utils::zip(zip, csv, flags = "-jq0")
  path <- file.path(month_dir, "files.csv")
  listing <- utils::read.csv(path)
  listing$size[listing$file == archive] <- file.size(zip)
  utils::write.csv(listing, path, row.names = FALSE)
  return(invisible(zip))
}

all_tables <- names(empresasbr_source$sources$cnpj$file_patterns)
