# empresasbr 0.2.0

This is the first version on CRAN.

## Upgrading from 0.1.0

* Files built with 0.1.0 still work, but queries cannot tell if a build of 0.1.0
  stopped before the last file. Run `cnpj_build()` again on the same months and
  tables while you have the ZIPs. It keeps the finished files, builds the
  missing ones and records whether each table is complete.
* Use `cnpj_build(overwrite = TRUE)` if a folder in the path of the files has a
  name like `uf=SP`, or if you built a ZIP that the source later replaced by one
  of the same size. Otherwise the build keeps the old Parquet files.

## Fixes that can change results

* Fixed `cnpj_build()` reading folder names like `uf=SP` in the path as column
  values, which could replace source values, drop rows or stop the build (#85).
* Fixed the extra column in queries when a folder in the path had a name like
  `ano=2026`.
* Fixed queries that read a sibling folder when the path had `*`, `?` or `[`.
  The same problem affected the duplicated-key check of `cnpj_build()` (#80) and
  the counts that it writes to the manifest (#86).
* Fixed queries of a relative `dir`, which read another folder or failed after
  the working directory changed.
* Fixed queries of tables whose build stopped before the last file, which
  returned only part of the rows. For builds made with this version,
  `cnpj_tbl()` now stops, and `cnpj_connect()` leaves out the table with a
  warning.
* Fixed simultaneous builds of one month, which could lose manifest rows.
  `cnpj_build()` now stops if another build is using the month (#62).
* Fixed `cnpj_build()` skipping a ZIP replaced by one of the same size (#69).
* Fixed `cnpj_download()` to delete and download again files that are not ZIP
  files, damaged ZIP files and older versions of the same size.
* Fixed `cnpj_add_cnpj()`, which joined the remaining parts when one was `NA`.
  The `cnpj` is now `NA` (#64).
* Fixed the missing country labels of `pais` codes without leading zeros, such
  as `23` for `023` (#68).
* Changed `cnpj_add_labels()` and `cnpj_estabelecimentos_full()` to stop when a
  lookup table has a code in more than one row, instead of repeating rows (#67).

## New features

* Added the `simples` table, with the companies in Simples Nacional and MEI, and
  `cnpj_add_simples()` to add their options to lazy tables.
* Added the `regime_tributario` and `imunes_isentas` tables, from the ECF, and
  `cnpj_add_regime()` to add the tax regime of a year to lazy tables. The `ecf`
  argument of `cnpj_connect()` and `cnpj_estabelecimentos_full()` selects their
  snapshot.
* Added `cnpj_example()`, the path of a small sample of real companies with
  invented partners, to try the query functions without a download (#90). The
  examples of the query functions and the "Get started" vignette run on it (#93).
* Added `cnpj_cache()` to list the months and ECF snapshots on disk with their
  sizes, and `cnpj_cache_clear()` to delete them (#91).
* Added the `cnae_secundaria_descricao` label to `cnpj_add_labels()`, for the
  result of `cnpj_cnaes_secundarias()` (#105).

## Other changes

* Raised the minimum versions to R 4.2.0, dbplyr 2.6.0 and duckdb 1.5.5.
* Changed the `cnpj_add_*()` helpers to keep the columns that `x` already has,
  add the missing ones and stop when there is none to add (#66).
* Changed `cnpj_estabelecimentos_full()` and `cnpj_add_labels()` to say how to
  get the lookup tables that are missing (#66).
* Added the columns `table_complete`, `source_crc32` and `padded_codes` to the
  build manifest.
* Fixed `cnpj_build()` failing on files whose first record has a line break
  inside a field that differs from the line ending of the file (#70).
* Fixed `cnpj_build()` leaving the temporary files of killed builds on disk
  (#69).
* Fixed `cnpj_download()` to apply `max_tries` to the requests for the source
  listing.
* Fixed remote reads on machines without DuckDB's httpfs extension, which the
  package now installs when a remote read needs it.
* Fixed queries and builds asking to create the folder `~/.duckdb` in
  interactive sessions (#111).
* Fixed an empty `dir`, which used the root of the disk. It now stops with an
  error (#91).

# empresasbr 0.1.0

* Added `cnpj_months()`, `cnpj_files()` and `cnpj_download()` to list and
  download monthly files. Downloads run in parallel, resume partial files and
  check sizes against the source listing.
* Added `cnpj_build()` to convert a month to Zstandard Parquet, one file per
  ZIP, with a manifest of rows, dropped duplicates and MD5 checksums.
* Added `cnpj_connect()` and `cnpj_tbl()` for lazy queries of local builds or
  builds served over HTTP(S).
* Added `cnpj_duplicates()` to return the rows whose key repeats in a month.
* Added `cnpj_add_cnpj()`, `cnpj_add_ibge()`, `cnpj_add_labels()`,
  `cnpj_cnaes_secundarias()` and `cnpj_estabelecimentos_full()` for derived
  columns and joins.
* Added the `empresasbr.cache_dir` option to set the download and build
  directory.
