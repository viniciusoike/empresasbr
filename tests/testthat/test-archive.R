test_that("CRC validation accepts intact archives", {
  expect_silent(cnpj_check_archive(test_path("fixtures", "integrity.zip")))
})

test_that("CRC validation rejects same-length payload corruption", {
  input <- test_path("fixtures", "integrity.zip")
  bytes <- readBin(input, "raw", n = file.info(input)$size)
  offset <- grepRaw("original", bytes, fixed = TRUE)
  bytes[offset + 0:7] <- charToRaw("modified")
  path <- tempfile(fileext = ".zip")
  on.exit(unlink(path))
  writeBin(bytes, path)
  expect_equal(file.info(path)$size, file.info(input)$size)
  err <- tryCatch(cnpj_check_archive(path), error = identity)
  expect_s3_class(err, "error")
  expect_match(conditionMessage(err), "integrity check")
  expect_match(conditionMessage(err$parent), "bad CRC")
})

test_that("archive failures retain the unzip diagnostic and exit status", {
  output <- structure("unsupported compression method", status = 81L)
  local_mocked_bindings(
    system2 = function(...) output,
    .package = "base"
  )
  err <- tryCatch(
    cnpj_check_archive(test_path("fixtures", "integrity.zip")),
    error = identity
  )
  expect_s3_class(err, "error")
  expect_match(conditionMessage(err), "exit status 81")
  expect_identical(conditionMessage(err$parent), as.character(output))
})

test_that("CRC validation fails closed without unzip", {
  local_mocked_bindings(Sys.which = function(...) "", .package = "base")
  expect_snapshot(
    error = TRUE,
    cnpj_check_archive(test_path("fixtures", "integrity.zip"))
  )
})
