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
- Added
  [`cnpj_cache()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cache.md)
  to list the months and ECF snapshots on disk with their sizes, and
  [`cnpj_cache_clear()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cache_clear.md)
  to delete them
  ([\#91](https://github.com/viniciusoike/empresasbr/issues/91)).
- Added the `ecf` argument to
  [`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_estabelecimentos_full.md),
  which now also connects the tables of
  [`cnpj_add_simples()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_simples.md)
  and
  [`cnpj_add_regime()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_regime.md)
  when they are built
  ([\#104](https://github.com/viniciusoike/empresasbr/issues/104)).
- Fixed
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
  to delete and download again files that are not ZIP files, damaged ZIP
  files and older versions of the same size.
- Fixed
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
  to apply `max_tries` to the requests for the source listing.
- Fixed
  [`cnpj_add_cnpj()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_cnpj.md),
  which joined the remaining parts when one was `NA`. The `cnpj` is now
  `NA` ([\#64](https://github.com/viniciusoike/empresasbr/issues/64)).
- Changed the `cnpj_add_*()` helpers to keep the columns that `x`
  already has, add the missing ones and stop when there is none to add
  ([\#66](https://github.com/viniciusoike/empresasbr/issues/66)).
- Changed
  [`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_estabelecimentos_full.md)
  and
  [`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md)
  to say how to get the lookup tables that are missing
  ([\#66](https://github.com/viniciusoike/empresasbr/issues/66)).
- Changed
  [`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md)
  and
  [`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_estabelecimentos_full.md)
  to stop when a lookup table has a code in more than one row, instead
  of repeating rows
  ([\#67](https://github.com/viniciusoike/empresasbr/issues/67)).
- Fixed the missing country labels of `pais` codes without leading
  zeros, such as `23` for `023`
  ([\#68](https://github.com/viniciusoike/empresasbr/issues/68)).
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
- Fixed
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
  failing on files whose first record has a line break inside a field
  that differs from the line ending of the file
  ([\#70](https://github.com/viniciusoike/empresasbr/issues/70)).
- Clarified in
  [`?cnpj_duplicates`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_duplicates.md)
  and
  [`?cnpj_build`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
  how the build compares copies, and when identical rows can remain
  ([\#72](https://github.com/viniciusoike/empresasbr/issues/72)).
- Fixed the duplicated-key check of
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md),
  which read a sibling folder when the path had `*`, `?` or `[`. The
  build now warns if it cannot check the keys
  ([\#80](https://github.com/viniciusoike/empresasbr/issues/80)).
- Fixed
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
  reading folder names like `uf=SP` in the path as column values, which
  could replace source values, drop rows or stop the build
  ([\#85](https://github.com/viniciusoike/empresasbr/issues/85)). Later
  builds keep files that already have this damage. If a folder in your
  path has a name like `uf=SP`, rebuild them with
  `cnpj_build(overwrite = TRUE)`.
- Fixed the counts that
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
  writes to the manifest when the path has `*`, `?` or `[` and a
  symbolic link to the same folder matches it
  ([\#86](https://github.com/viniciusoike/empresasbr/issues/86)).
- Fixed an empty `dir`, which used the root of the disk. It now stops
  with an error
  ([\#91](https://github.com/viniciusoike/empresasbr/issues/91)).
- Fixed local queries that read a sibling folder when the path had `*`,
  `?` or `[`.
- Fixed queries of a relative `dir`, which read another folder or failed
  after the working directory changed.
- Fixed the extra column in queries when a folder in the path had a name
  like `ano=2026`.
- Changed the examples of the build, query and derived column functions
  and the “Get started” vignette to run on the sample of
  [`cnpj_example()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_example.md)
  ([\#93](https://github.com/viniciusoike/empresasbr/issues/93)).
- Added
  [`cnpj_example()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_example.md),
  the path of a small sample of real companies with invented partners,
  to try the query functions without a download.
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md),
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
  and
  [`cnpj_cache_clear()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cache_clear.md)
  refuse to change it
  ([\#90](https://github.com/viniciusoike/empresasbr/issues/90)).
- Added the `cnae_secundaria_descricao` label to
  [`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md),
  for the result of
  [`cnpj_cnaes_secundarias()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cnaes_secundarias.md)
  ([\#105](https://github.com/viniciusoike/empresasbr/issues/105)).
- Fixed
  [`cnpj_add_regime()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_regime.md)
  dropping the letters that CNPJs can have since July 2026, which gave a
  company no regime or the regime of another one
  ([\#100](https://github.com/viniciusoike/empresasbr/issues/100)).
- Fixed
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
  stopping at a damaged or replaced ZIP when the path of the cache
  starts with `~`
  ([\#101](https://github.com/viniciusoike/empresasbr/issues/101)).
- Fixed queries and builds asking to create the folder `~/.duckdb` in
  interactive sessions. The minimum duckdb version is now 1.5.5
  ([\#111](https://github.com/viniciusoike/empresasbr/issues/111)).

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
