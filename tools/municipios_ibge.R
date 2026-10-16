# RFB to IBGE municipality crosswalk ----

# Builds inst/municipios_ibge.csv from the Tesouro Nacional list of SIAFI
# municipalities. The RFB uses the SIAFI (TOM) code in the `municipio` column
# of `estabelecimentos`. Run from the package root:
# Rscript tools/municipios_ibge.R

url <- paste0(
  "https://www.tesourotransparente.gov.br/ckan/dataset/",
  "abb968cb-3710-4f85-89cf-875c91b9c7f6/resource/",
  "eebb3bc6-9eea-4496-8bcf-304f33155282/download/tabmun.csv"
)

# Municipalities missing from the Tesouro list; check the IBGE code at
# https://servicodados.ibge.gov.br/api/v1/localidades/municipios
additions <- data.frame(
  codigo = "1182",
  municipio_ibge = "5101837",
  uf = "MT",
  nome = "BOA ESPERANCA DO NORTE"
)

# Download ----

path <- tempfile(fileext = ".csv")
response <- httr2::request(url) |>
  httr2::req_retry(max_tries = 5) |>
  httr2::req_timeout(60) |>
  httr2::req_perform(path = path)

source <- utils::read.csv2(
  path,
  header = FALSE,
  colClasses = "character",
  col.names = c("codigo", "cnpj", "nome", "uf", "municipio_ibge"),
  fileEncoding = "latin1"
)

# Clean ----

source$nome <- trimws(source$nome)
# "DEMAIS MUNICIPIOS" rows use 0000000 instead of an IBGE code.
source <- source[grepl("^[1-5][0-9]{6}$", source$municipio_ibge), ]
crosswalk <- rbind(
  source[, c("codigo", "municipio_ibge", "uf", "nome")],
  additions[!additions$codigo %in% source$codigo, ]
)
crosswalk <- crosswalk[order(crosswalk$codigo), ]

if (
  anyDuplicated(crosswalk$codigo) ||
    anyDuplicated(crosswalk$municipio_ibge) ||
    !all(grepl("^[0-9]{4}$", crosswalk$codigo))
) {
  cli::cli_abort("The crosswalk must map each 4-digit code to one IBGE code.")
}

# Write ----

utils::write.csv(
  crosswalk,
  file.path("inst", "municipios_ibge.csv"),
  row.names = FALSE,
  fileEncoding = "UTF-8"
)
cli::cli_alert_success(
  "Wrote {nrow(crosswalk)} municipalities to {.path inst/municipios_ibge.csv}."
)
