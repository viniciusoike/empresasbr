test_that("cnpj_duplicates() returns rows whose key repeats across files", {
  dir <- local_month_dir(extra = c(empresas = "Empresas1.zip"))
  suppressMessages(suppressWarnings(
    cnpj_build("2026-09", tables = "empresas", dir = dir)
  ))
  query <- cnpj_duplicates("empresas", dir = dir)
  on.exit(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  expect_s3_class(query, "tbl_sql")
  result <- dplyr::collect(query)
  expect_identical(result$cnpj_basico, c("00012345", "00012345"))
  expect_named(result, cnpj_schema("empresas")$column)
})

test_that("cnpj_duplicates() uses every key column", {
  dir <- local_month_dir()
  row <- readLines(test_path("fixtures", "estabelecimentos.csv"))
  # Same cnpj_basico, different cnpj_ordem: two establishments, not a duplicate.
  branch <- sub("^00012345;0001;", "00012345;0002;", row, useBytes = TRUE)
  expect_false(identical(branch, row))
  replace_month_archive(
    dir,
    "Estabelecimentos0.zip",
    paste(c(row, branch), collapse = "\n")
  )
  manifest <- suppressMessages(
    cnpj_build("2026-09", tables = "estabelecimentos", dir = dir)
  )
  expect_equal(manifest$rows, 2)
  query <- cnpj_duplicates("estabelecimentos", dir = dir)
  on.exit(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  expect_equal(nrow(dplyr::collect(query)), 0)
})

test_that("conflicting Simples rows are kept, reported and returned", {
  dir <- local_month_dir()
  replace_month_archive(
    dir,
    "Simples.zip",
    paste(
      '"99990001";"S";"20200115";"00000000";"N";"00000000";"00000000"',
      '"99990002";"S";"20200115";"00000000";"N";"00000000";"00000000"',
      '"99990002";"N";"20200115";"20201231";"N";"00000000";"00000000"',
      sep = "\n"
    )
  )
  expect_snapshot(
    manifest <- cnpj_build("2026-09", tables = "simples", dir = dir),
    transform = hide_dir(dir)
  )
  expect_equal(manifest$rows, 3)
  expect_equal(manifest$duplicate_rows, 0)
  expect_equal(manifest$blank_rows, 0)

  query <- cnpj_duplicates("simples", dir = dir)
  on.exit(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  result <- dplyr::collect(query)
  expect_named(result, cnpj_schema("simples")$column)
  result <- result[order(result$opcao_simples), ]
  expect_identical(result$cnpj_basico, c("99990002", "99990002"))
  expect_identical(result$opcao_simples, c("N", "S"))
  expect_equal(result$data_exclusao_simples, as.Date(c("2020-12-31", NA)))
})

test_that("cnpj_duplicates() rejects tables without a key", {
  expect_snapshot(error = TRUE, cnpj_duplicates("socios"))
  expect_snapshot(error = TRUE, cnpj_duplicates(c("empresas", "cnaes")))
})

test_that("the build warns about duplicated keys in every keyed table", {
  dir <- local_month_dir(extra = c(estabelecimentos = "Estabelecimentos1.zip"))
  expect_snapshot(
    invisible(cnpj_build("2026-09", tables = "estabelecimentos", dir = dir)),
    transform = hide_dir(dir)
  )
})
