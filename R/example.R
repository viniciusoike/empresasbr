#' Path to the example data
#'
#' Returns the path of a small sample that ships with the package. Use it as
#' `dir` to try the query functions without a download. The directory has the
#' same layout as the cache, with the month `2026-11` and the ECF snapshot
#' `2026-12`.
#'
#' The sample is for examples and tests, not for analysis. It has a few hundred
#' companies, chosen to show different legal natures, states and tax regimes, so
#' counts and shares say nothing about companies in Brazil. São Paulo and Acre
#' are overrepresented on purpose, because the examples in the help pages filter
#' on them, so counts by state do not describe the country either. The six lookup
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
#'   are also left out if their name shares a word with the name of a partner,
#'   has a partner's initials or looks like the name of a person.
#'
#' @section Building from the example:
#' `Motivos.zip` is the only source file in the sample. To try [cnpj_build()],
#' copy it and `files.csv` to a `2026-11` folder in a directory of your own and
#' select `tables = "motivos"`. [cnpj_build()], [cnpj_download()] and
#' [cnpj_cache_clear()] stop if `dir` is the example directory, because they write
#' or delete files.
#'
#' @return The path of the example directory, as a string.
#' @export
#' @examples
#' con <- cnpj_connect(dir = cnpj_example())
#' dplyr::tbl(con, "empresas") |>
#'   dplyr::count(natureza_juridica, sort = TRUE) |>
#'   utils::head(5) |>
#'   dplyr::collect()
#' DBI::dbDisconnect(con, shutdown = TRUE)
cnpj_example <- function() {
  return(system.file("example", package = "empresasbr", mustWork = TRUE))
}

# Stops if a function would write to the example directory or delete from it,
# because it belongs to the installed package. Paths are resolved first, so
# links and relative paths to the directory, and folders inside it, are found
# too.
cnpj_check_not_example <- function(dir, call = parent.frame()) {
  example <- system.file("example", package = "empresasbr")
  if (!nzchar(example)) {
    return(invisible(dir))
  }
  resolved <- cnpj_resolve_path(path.expand(dir))
  example <- normalizePath(example, winslash = "/")
  if (startsWith(paste0(resolved, "/"), paste0(example, "/"))) {
    cli::cli_abort(
      c(
        "{.arg dir} cannot be the example data of the package.",
        i = "Copy the files you need to a temporary directory, such as {.code file.path(tempdir(), \"cnpj\")}, and use that."
      ),
      class = "empresasbr_example_dir",
      call = call
    )
  }
  return(invisible(dir))
}

# normalizePath() resolves only paths that exist. This also resolves folders
# that a function would create, and links to them.
cnpj_resolve_path <- function(path) {
  if (file.exists(path)) {
    return(normalizePath(path, winslash = "/"))
  }
  parent <- dirname(path)
  if (parent == path) {
    return(path)
  }
  target <- Sys.readlink(path)
  if (!is.na(target) && nzchar(target)) {
    is_absolute <- grepl("^(/|[A-Za-z]:)", target)
    return(cnpj_resolve_path(
      if (is_absolute) target else file.path(parent, target)
    ))
  }
  parent <- cnpj_resolve_path(parent)
  resolved <- switch(
    basename(path),
    ".." = dirname(parent),
    "." = parent,
    file.path(parent, basename(path))
  )
  # Without a missing folder and its `..`, the path may exist.
  return(if (resolved == path) path else cnpj_resolve_path(resolved))
}
