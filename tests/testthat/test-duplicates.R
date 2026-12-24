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

test_that("ECF keys repeated within and across files are kept and returned", {
  local_ecf_server()
  dir <- withr::local_tempdir()
  download_ecf(dir)
  warnings <- character()
  manifest <- withCallingHandlers(
    suppressMessages(cnpj_build(tables = "regime_tributario", dir = dir)),
    warning = function(w) {
      warnings <<- c(warnings, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  # Every row of the fixtures is in the build.
  expect_equal(sum(manifest$rows), 23)
  expect_length(warnings, 1)
  expect_match(warnings, "\"regime_tributario\" has 6 duplicated keys")
  expect_match(warnings, "cnpj_duplicates(\"regime_tributario\")", fixed = TRUE)

  query <- cnpj_duplicates("regime_tributario", dir = dir)
  withr::defer(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  expect_s3_class(query, "tbl_sql")
  result <- sort_ecf(dplyr::collect(query))
  expect_named(result, cnpj_schema("regime_tributario")$column)
  regimes <- split(result$forma_de_tributacao, result$cnpj)
  expect_identical(
    regimes,
    list(
      # The same mixed regime, once in each file it names.
      "22.000.002/0001-00" = rep("LUCRO PRESUMIDO/ARBITRADO", 2),
      "23.000.003/0001-00" = rep("LUCRO REAL/ARBITRADO", 2),
      "24.000.004/0001-00" = rep("LUCRO PRESUMIDO/REAL/ARBITRADO", 3),
      "25.000.005/0001-00" = rep("LUCRO PRESUMIDO/REAL", 2),
      # Different regimes within Lucro Presumido, one of them also in Lucro
      # Real.
      "26.000.006/0001-00" = c(
        "LUCRO PRESUMIDO",
        "LUCRO PRESUMIDO/REAL",
        "LUCRO PRESUMIDO/REAL"
      ),
      # Different regimes in two files.
      "27.000.007/0001-00" = c("LUCRO PRESUMIDO", "LUCRO REAL")
    )
  )
})

test_that("cnpj_duplicates() reads an explicit ECF snapshot", {
  dir <- local_two_snapshots()
  query <- cnpj_duplicates("regime_tributario", month = "2026-10", dir = dir)
  withr::defer(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  # Without the Lucro Real of 2026-12, fewer keys repeat.
  expect_setequal(
    dplyr::collect(query)$cnpj,
    c("22.000.002/0001-00", "24.000.004/0001-00", "26.000.006/0001-00")
  )
})

test_that("periods of one immune or exempt entity are not duplicates", {
  local_ecf_server()
  dir <- withr::local_tempdir()
  download_ecf(dir, tables = "imunes_isentas")
  built <- record_build(tables = "imunes_isentas", dir = dir)
  expect_equal(built$manifest$rows, 18)
  expect_length(built$warnings, 0)
  query <- cnpj_duplicates("imunes_isentas", dir = dir)
  withr::defer(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  result <- dplyr::collect(query)
  expect_named(result, imunes_columns)
  expect_equal(nrow(result), 0)
})

test_that("conflicting returns of immune and exempt entities are kept", {
  built <- build_imunes(list(
    "imunes-e-isentas-2023-2024.csv" = imunes_csv(
      # Two regimes for one period, in one CSV.
      imunes_row(cnpj = "41.000.001/0001-00", forma_trib = "IMUNE DE IRPJ"),
      imunes_row(cnpj = "41.000.001/0001-00", forma_trib = "ISENTO DO IRPJ"),
      # Two names for one period, across CSVs.
      imunes_row(cnpj = "41.000.002/0001-00", razao_social = "NOME UM"),
      # Another period, and another SCP in the same period.
      imunes_row(cnpj = "41.000.001/0001-00", dt_fin = "30/06/2024"),
      imunes_row(cnpj = "41.000.001/0001-00", cod_scp = "1")
    ),
    "imunes-e-isentas-2025.csv" = imunes_csv(
      imunes_row(cnpj = "41.000.002/0001-00", razao_social = "NOME DOIS")
    )
  ))
  expect_equal(built$manifest$rows, 6)
  expect_equal(built$manifest$duplicate_rows, 0)
  expect_equal(built$manifest$blank_rows, 0)
  expect_length(built$warnings, 1)
  expect_match(
    built$warnings,
    "\"imunes_isentas\" has 2 duplicated keys (cnpj, cod_scp, dt_ini, and dt_fin)",
    fixed = TRUE
  )
  expect_match(
    built$warnings,
    "cnpj_duplicates(\"imunes_isentas\")",
    fixed = TRUE
  )

  query <- cnpj_duplicates("imunes_isentas", month = "2026-12", dir = built$dir)
  withr::defer(DBI::dbDisconnect(dbplyr::remote_con(query), shutdown = TRUE))
  result <- sort_ecf(dplyr::collect(query))
  expect_identical(
    paste(result$cnpj, result$razao_social, result$forma_trib),
    c(
      "41.000.001/0001-00 ENTIDADE FICTICIA IMUNE DE IRPJ",
      "41.000.001/0001-00 ENTIDADE FICTICIA ISENTO DO IRPJ",
      "41.000.002/0001-00 NOME DOIS ISENTO DO IRPJ",
      "41.000.002/0001-00 NOME UM ISENTO DO IRPJ"
    )
  )
  expect_equal(result$dt_fin, as.Date(rep("2024-12-31", 4)))
  expect_identical(result$cod_scp, rep("0", 4))
})
