# Changelog

## empresasbr (development version)

- Added the columns of the ECF tax regime files (lucro real, presumido
  and arbitrado) to `inst/schema.csv`.
- Raised the minimum dbplyr version to 2.6.0, which recent duckdb
  releases need for their dplyr translations.
- Added the Simples Nacional and MEI columns to `inst/schema.csv`.
- Added the `simples` table to the download, build and query functions.
- Added the `regime_tributario` table to the download, build and query
  functions, and the `ecf` argument to
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md).
- Added the `imunes_isentas` table to the download, build and query
  functions, and the `padded_codes` column to the build manifest.
- Added
  [`cnpj_add_simples()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_simples.md)
  and
  [`cnpj_add_regime()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_regime.md)
  to add the Simples Nacional and MEI options and the tax regime of a
  year to lazy tables.
- Added the `table_complete` column to the build manifest, so queries no
  longer read tables whose build stopped before the last file.
- Fixed
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
  to delete and download again files that are not ZIP files, damaged ZIP
  files and older versions of the same size.
- Fixed
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
  to apply `max_tries` to the requests for the source listing.
- Fixed remote reads on machines without DuckDB’s httpfs extension,
  which the package now installs when a remote read needs it.
- Fixed simultaneous builds of one month, which could lose manifest
  rows.
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
  now stops if another build is using the month
  ([\#62](https://github.com/viniciusoike/empresasbr/issues/62)).
- Fixed
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
  skipping a ZIP replaced by one of the same size, with the new manifest
  column `source_crc32`, and leaving the temporary files of killed
  builds on disk
  ([\#69](https://github.com/viniciusoike/empresasbr/issues/69)).

## empresasbr 0.1.0

- Added
  [`cnpj_months()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_months.md),
  [`cnpj_files()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_files.md)
  and
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
  to list and download monthly files. Downloads run in parallel, resume
  partial files and check sizes against the source listing.
- Added
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
  to convert a month to Zstandard Parquet, one file per ZIP, with a
  manifest of rows, dropped duplicates and MD5 checksums.
- Added
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md)
  and
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_tbl.md)
  for lazy queries of local builds or builds served over HTTP(S).
- Added
  [`cnpj_duplicates()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_duplicates.md)
  to return the rows whose key repeats in a month.
- Added
  [`cnpj_add_cnpj()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_cnpj.md),
  [`cnpj_add_ibge()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_ibge.md),
  [`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md),
  [`cnpj_cnaes_secundarias()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cnaes_secundarias.md)
  and
  [`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_estabelecimentos_full.md)
  for derived columns and joins.
- Added the `empresasbr.cache_dir` option to set the download and build
  directory.
