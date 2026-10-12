fetch_fixture <- function(env = parent.frame()) {
  dir <- withr::local_tempdir(.local_envir = env)
  file <- c("Empresas0.zip", "Empresas1.zip", "Cnaes.zip")
  return(data.frame(
    month = "2026-09",
    table = c("empresas", "empresas", "cnaes"),
    file = file,
    size = c(10, 20, 5),
    url = paste0(cnpj_source$base_url, "2026-09/", file),
    path = file.path(dir, file)
  ))
}
