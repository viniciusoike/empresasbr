#' Path to the example data
#'
#' Returns the path of a small sample that ships with the package. Use it as
#' `dir` to try the query functions without a download. The directory has the
#' same layout as the cache, with the month `2026-11` and the ECF snapshot
#' `2026-12`.
#'
#' The sample is for examples and tests, not for analysis. It has a few hundred
#' companies, chosen to show different legal natures, states and tax regimes, so
#' counts and shares say nothing about companies in Brazil. The six lookup
#' tables are complete.
#'
#' @section Changes to the source data:
#' The companies and their establishments are real, but the rows were filtered
#' and edited to leave out personal data.
#'
#' * The partners in `socios` are invented, and so is the number of partners of
#'   each company. Names are `SOCIO FICTICIO` and a number, and the documents
#'   belong to no one.
#' * Email, phones, fax, postcode and street address are blank in
#'   `estabelecimentos`.
#' * There are no individual entrepreneurs, MEIs or natural persons. Companies
#'   are also left out if their name shares a word with the name of a partner or
#'   looks like the name of a person.
#'
#' @section Building from the example:
#' `Motivos.zip` is the only source file in the sample. To try [cnpj_build()],
#' copy it and `files.csv` to a `2026-11` folder in a directory of your own and
#' select `tables = "motivos"`. The package folder is not a place to write files.
#'
#' @return The path of the example directory, as a string.
#' @export
#' @examples
#' con <- cnpj_connect(dir = cnpj_example())
#' dplyr::tbl(con, "empresas") |>
#'   dplyr::count(natureza_juridica, sort = TRUE)
#' DBI::dbDisconnect(con, shutdown = TRUE)
cnpj_example <- function() {
  return(system.file("example", package = "empresasbr", mustWork = TRUE))
}
