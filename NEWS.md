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
* Fixed remote reads on machines without DuckDB's httpfs extension, which the
  package now installs when a remote read needs it.
* Fixed local queries that read a sibling folder when the path had `*`, `?` or
  `[`.
* Fixed queries of a relative `dir`, which read another folder or failed after
  the working directory changed.
* Fixed the extra column in queries when a folder in the path had a name like
  `ano=2026`.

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
