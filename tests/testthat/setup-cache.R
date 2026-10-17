# Tests must never read or write the user cache.
withr::local_options(
  empresasbr.cache_dir = withr::local_tempdir(
    .local_envir = testthat::teardown_env()
  ),
  .local_envir = testthat::teardown_env()
)
