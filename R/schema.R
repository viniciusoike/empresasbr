cnpj_schema <- function(table) {
  path <- system.file("schema.csv", package = "empresasbr", mustWork = TRUE)
  schema <- utils::read.csv(path, stringsAsFactors = FALSE)
  if (length(table) != 1L || is.na(table) || !table %in% schema$table) {
    cli::cli_abort("{.arg table} must name one of the nine CNPJ schemas.")
  }
  schema <- schema[schema$table == table, ]
  schema <- schema[order(schema$position), c("column", "type", "cleaning")]
  rownames(schema) <- NULL
  return(schema)
}

# Columns that identify a row. socios has no key: a company can list the same
# partner more than once.
cnpj_keys <- list(
  empresas = "cnpj_basico",
  estabelecimentos = c("cnpj_basico", "cnpj_ordem", "cnpj_dv"),
  socios = character(),
  cnaes = "codigo",
  motivos = "codigo",
  municipios = "codigo",
  naturezas = "codigo",
  paises = "codigo",
  qualificacoes = "codigo"
)
