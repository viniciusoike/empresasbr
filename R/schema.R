cnpj_schema <- function(table) {
  path <- system.file("schema.csv", package = "empresasbr", mustWork = TRUE)
  schema <- utils::read.csv(path, stringsAsFactors = FALSE)
  if (length(table) != 1L || is.na(table) || !table %in% schema$table) {
    cli::cli_abort("{.arg table} must name one of the CNPJ schemas.")
  }
  schema <- schema[schema$table == table, ]
  schema <- schema[order(schema$position), c("column", "type", "cleaning")]
  rownames(schema) <- NULL
  return(schema)
}

# Columns that identify a row. socios has no key, so only its exact duplicate
# rows are dropped.
cnpj_keys <- list(
  empresas = "cnpj_basico",
  estabelecimentos = c("cnpj_basico", "cnpj_ordem", "cnpj_dv"),
  socios = character(),
  cnaes = "codigo",
  motivos = "codigo",
  municipios = "codigo",
  naturezas = "codigo",
  paises = "codigo",
  qualificacoes = "codigo",
  simples = "cnpj_basico",
  # A company files one return for itself and one for each SCP. Repeated keys
  # with different regimes are conflicts to report, so the regime is not a key.
  regime_tributario = c("ano", "cnpj", "cnpj_da_scp"),
  # A return covers a period, and a company can split a year into several.
  imunes_isentas = c("cnpj", "cod_scp", "dt_ini", "dt_fin")
)
