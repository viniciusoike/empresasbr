mock_listing <- function(responses, env = parent.frame()) {
  i <- 0L
  testthat::local_mocked_bindings(
    req_perform1 = function(req, ...) {
      i <<- i + 1L
      expect_identical(req$method, "PROPFIND")
      if (inherits(responses[[i]], "condition")) {
        stop(responses[[i]])
      }
      return(responses[[i]])
    },
    .package = "httr2",
    .env = env
  )
}

listing_response <- function(status = 207L, body = NULL) {
  if (is.null(body)) {
    body <- '<d:multistatus xmlns:d="DAV:"><d:response><d:href>/2026-09/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response><d:response><d:href>/Estabelecimentos0.zip</d:href><d:propstat><d:prop><d:getcontentlength>1234</d:getcontentlength><d:resourcetype/></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response></d:multistatus>'
  }
  return(httr2::response(status, body = charToRaw(body)))
}

test_that("PROPFIND retries empty 200 and malformed 207 responses", {
  mock_listing(list(
    listing_response(200, ""),
    listing_response(207, "bad XML"),
    listing_response()
  ))
  result <- cnpj_source_listing(backoff = function(n) 0)
  expect_named(result, c("name", "size", "directory", "modified"))
  expect_identical(result$name, c("2026-09", "Estabelecimentos0.zip"))
  expect_equal(result$size, c(NA_real_, 1234))
  expect_identical(result$directory, c(TRUE, FALSE))
})

test_that("a failed listing cannot masquerade as an empty success", {
  mock_listing(rep(list(listing_response(200, "")), 2))
  expect_snapshot(
    error = TRUE,
    cnpj_source_listing(
      max_tries = 2,
      backoff = function(n) 0
    )
  )
})

test_that("download failures and wrong sizes are rejected", {
  path <- tempfile()
  writeBin(as.raw(1:4), path)
  on.exit(unlink(path))
  expect_silent(cnpj_check_download(
    data.frame(success = TRUE, status_code = 206L),
    path,
    4
  ))
  expect_snapshot(
    error = TRUE,
    cnpj_check_download(
      data.frame(success = TRUE, status_code = 200L),
      path,
      5
    )
  )
  expect_snapshot(
    error = TRUE,
    cnpj_check_download(
      data.frame(success = FALSE, status_code = 200L),
      path,
      4
    )
  )
})


test_that("network failures retry without accepting an empty listing", {
  mock_listing(list(simpleError("connection reset"), listing_response()))
  result <- cnpj_source_listing(backoff = function(n) 0)
  expect_equal(nrow(result), 2L)
})

test_that("exhausted transport retries preserve the final cause", {
  cause <- simpleError("TLS certificate verification failed")
  mock_listing(list(simpleError("connection reset"), cause))
  err <- tryCatch(
    cnpj_source_listing(max_tries = 2, backoff = function(n) 0),
    error = identity
  )
  expect_s3_class(err, "error")
  expect_identical(err$parent, cause)
  expect_match(conditionMessage(err), "TLS certificate verification failed")
})

test_that("a missing folder stops without retrying", {
  mock_listing(list(listing_response(404, "Not found"), listing_response()))
  err <- tryCatch(
    cnpj_source_listing("2020-01/", backoff = function(n) 0),
    error = identity
  )
  expect_s3_class(err, "empresasbr_source_not_found")
  expect_match(conditionMessage(err), "2020-01")
})

test_that("the listing request URL comes from cnpj_source_url()", {
  urls <- character()
  local_mocked_bindings(
    req_perform1 = function(req, ...) {
      urls <<- c(urls, req$url)
      return(listing_response())
    },
    .package = "httr2"
  )
  cnpj_source_listing("2026-09/", backoff = function(n) 0)
  cnpj_source_listing(backoff = function(n) 0)
  expect_length(urls, 2L)
  expect_identical(
    sub("[?].*$", "", urls),
    c(cnpj_source_url(file = "2026-09/"), cnpj_source_url())
  )
})
