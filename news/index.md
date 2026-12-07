# Changelog

## empresasbr 0.0.0.9000

- Moved the source URL, share token, file patterns and month format into
  one configuration that can describe several sources
  ([\#21](https://github.com/viniciusoike/empresasbr/issues/21)).
- Added
  [`cnpj_duplicates()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_duplicates.md)
  to return the rows whose key repeats in a month.
- Changed
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  to warn about duplicated keys in every table with a key, not only
  `empresas`.
- Changed
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  to drop exact duplicate rows, and blank rows that duplicate a key,
  within each source file. The manifest records the counts in
  `duplicate_rows` and `blank_rows`; files built without these columns
  are rebuilt.
- Changed
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_download.md)
  and
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  to require `tables`; calling them without a selection now errors and
  lists the nine tables.
- Added the `empresasbr.cache_dir` option to set the default download
  and build directory.
- Added
  [`cnpj_add_cnpj()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_cnpj.md),
  [`cnpj_add_ibge()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_ibge.md),
  [`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_labels.md)
  and
  [`cnpj_cnaes_secundarias()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_cnaes_secundarias.md)
  for lazy derived columns and tables, and
  [`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_estabelecimentos_full.md)
  to join establishments with companies, IBGE codes and labels.
- Changed
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_tbl.md)
  connections to also hold the month’s lookup tables.
- Added
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_connect.md)
  and
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_tbl.md)
  for lazy local and HTTP(S) Parquet queries using the build manifest.
- Fixed
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  to verify Parquet sizes and checksums before resuming, rebuild changed
  source metadata, preserve published files during failed rebuilds and
  stop if the manifest cannot be published
  ([\#3](https://github.com/viniciusoike/empresasbr/issues/3)).
- Added
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md),
  which converts a downloaded month to Zstandard Parquet with one file
  per source archive. It checks each ZIP, streams the CSV out of it
  without extracting, resumes interrupted builds and writes a manifest
  with rows, invalid dates, NUL bytes and MD5 checksums. It warns about
  empty files and duplicated `cnpj_basico` values in `empresas`.
- Conversion now drops NUL bytes, which pad some text fields in the
  source, and counts them.
- [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_download.md)
  saves the month listing as `files.csv`, so builds can check the
  downloads offline.
- Added
  [`cnpj_months()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_months.md),
  [`cnpj_files()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_files.md)
  and
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_download.md).
  Downloads run in parallel, resume partial files, retry incomplete ones
  and check sizes against the source listing. Files are cached by month
  under [`tools::R_user_dir()`](https://rdrr.io/r/tools/userdir.html) by
  default.
- Raised source retries to 10 attempts, with waits up to 1 minute for
  listings and 5 minutes for downloads.
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_download.md)
  gains `max_tries`.
- [`cnpj_files()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_files.md)
  lists an explicit month directly and reports a missing month without
  retrying.
- Preserved transport error causes after source retries and checked ZIP
  CRC integrity before source-spike extraction.
- Added source schemas and edge-case CSV fixtures for the nine roadmap
  tables.
- Added an opt-in source spike for WebDAV listing, download resume and
  faithful Parquet conversion, plus package checks and formatting in
  GitHub Actions.
