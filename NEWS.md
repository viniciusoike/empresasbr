# empresasbr (development version)

* Added the columns of the ECF tax regime files (lucro real, presumido and
  arbitrado) to `inst/schema.csv`.
* Raised the minimum dbplyr version to 2.6.0, which recent duckdb releases
  need for their dplyr translations.
* Added the Simples Nacional and MEI columns to `inst/schema.csv`.
* Added the `simples` table to the download, build and query functions.
* Added the `regime_tributario` table to the download, build and query
  functions, and the `ecf` argument to `cnpj_connect()`.
* Added the `imunes_isentas` table to the download, build and query functions,
  and the `padded_codes` column to the build manifest.
* Added `cnpj_add_simples()` and `cnpj_add_regime()` to add the Simples Nacional
  and MEI options and the tax regime of a year to lazy tables.
* Added the `table_complete` column to the build manifest, so queries no longer
  read tables whose build stopped before the last file.
* Added `cnpj_cache()` to list the months and ECF snapshots on disk with their
  sizes, and `cnpj_cache_clear()` to delete them (#91).
* Added the `ecf` argument to `cnpj_estabelecimentos_full()`, which now also
  connects the tables of `cnpj_add_simples()` and `cnpj_add_regime()` when they
  are built (#104).
* Fixed `cnpj_download()` to delete and download again files that are not ZIP
  files, damaged ZIP files and older versions of the same size.
* Fixed `cnpj_download()` to apply `max_tries` to the requests for the source
  listing.
* Fixed `cnpj_add_cnpj()`, which joined the remaining parts when one was `NA`.
  The `cnpj` is now `NA` (#64).
* Changed the `cnpj_add_*()` helpers to keep the columns that `x` already has,
  add the missing ones and stop when there is none to add (#66).
* Changed `cnpj_estabelecimentos_full()` and `cnpj_add_labels()` to say how to
  get the lookup tables that are missing (#66).
* Changed `cnpj_add_labels()` and `cnpj_estabelecimentos_full()` to stop when a
  lookup table has a code in more than one row, instead of repeating rows (#67).
* Fixed the missing country labels of `pais` codes without leading zeros, such
  as `23` for `023` (#68).
* Fixed remote reads on machines without DuckDB's httpfs extension, which the
  package now installs when a remote read needs it.
* Fixed simultaneous builds of one month, which could lose manifest rows.
  `cnpj_build()` now stops if another build is using the month (#62).
* Fixed `cnpj_build()` skipping a ZIP replaced by one of the same size, with the
  new manifest column `source_crc32`, and leaving the temporary files of killed
  builds on disk (#69).
* Fixed `cnpj_build()` failing on files whose first record has a line break
  inside a field that differs from the line ending of the file (#70).
* Clarified in `?cnpj_duplicates` and `?cnpj_build` how the build compares
  copies, and when identical rows can remain (#72).
* Fixed the duplicated-key check of `cnpj_build()`, which read a sibling folder
  when the path had `*`, `?` or `[`. The build now warns if it cannot check the
  keys (#80).
* Fixed `cnpj_build()` reading folder names like `uf=SP` in the path as column
  values, which could replace source values, drop rows or stop the build (#85).
  Later builds keep files that already have this damage. If a folder in your
  path has a name like `uf=SP`, rebuild them with
  `cnpj_build(overwrite = TRUE)`.
* Fixed the counts that `cnpj_build()` writes to the manifest when the path has
  `*`, `?` or `[` and a symbolic link to the same folder matches it (#86).
* Fixed an empty `dir`, which used the root of the disk. It now stops with an
  error (#91).
* Fixed local queries that read a sibling folder when the path had `*`, `?` or
  `[`.
* Fixed queries of a relative `dir`, which read another folder or failed after
  the working directory changed.
* Fixed the extra column in queries when a folder in the path had a name like
  `ano=2026`.
* Changed the examples of the build, query and derived column functions and the
  "Get started" vignette to run on the sample of `cnpj_example()` (#93).
* Added `cnpj_example()`, the path of a small sample of real companies with
  invented partners, to try the query functions without a download.
  `cnpj_build()`, `cnpj_download()` and `cnpj_cache_clear()` refuse to change
  it (#90).
* Added the `cnae_secundaria_descricao` label to `cnpj_add_labels()`, for the
  result of `cnpj_cnaes_secundarias()` (#105).
* Fixed `cnpj_add_regime()` dropping the letters that CNPJs can have since July
  2026, which gave a company no regime or the regime of another one (#100).
* Fixed `cnpj_download()` stopping at a damaged or replaced ZIP when the path of
  the cache starts with `~` (#101).
* Fixed queries and builds asking to create the folder `~/.duckdb` in
  interactive sessions. The minimum duckdb version is now 1.5.5 (#111).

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
