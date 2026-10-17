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
