# Changelog

## empresasbr 0.2.0

This is the first version on CRAN.

### Upgrading from 0.1.0

- Files built with 0.1.0 still work, but queries cannot tell if a build
  of 0.1.0 stopped before the last file. Run
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  again on the same months and tables while you have the ZIPs. It keeps
  the finished files, builds the missing ones and records whether each
  table is complete.
- Use `cnpj_build(overwrite = TRUE)` if a folder in the path of the
  files has a name like `uf=SP`, or if you built a ZIP that the source
  later replaced by one of the same size. Otherwise the build keeps the
  old Parquet files.

### Fixes that can change results

- Fixed
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  reading folder names like `uf=SP` in the path as column values, which
  could replace source values, drop rows or stop the build
  ([\#85](https://github.com/viniciusoike/empresasbr/issues/85)).
- Fixed the extra column in queries when a folder in the path had a name
  like `ano=2026`.
- Fixed queries that read a sibling folder when the path had `*`, `?` or
  `[`. The same problem affected the duplicated-key check of
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  ([\#80](https://github.com/viniciusoike/empresasbr/issues/80)) and the
  counts that it writes to the manifest
  ([\#86](https://github.com/viniciusoike/empresasbr/issues/86)).
- Fixed queries of a relative `dir`, which read another folder or failed
  after the working directory changed.
- Fixed queries of tables whose build stopped before the last file,
  which returned only part of the rows. For builds made with this
  version,
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_tbl.md)
  now stops, and
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_connect.md)
  leaves out the table with a warning.
- Fixed simultaneous builds of one month, which could lose manifest
  rows.
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  now stops if another build is using the month
  ([\#62](https://github.com/viniciusoike/empresasbr/issues/62)).
- Fixed
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  skipping a ZIP replaced by one of the same size
  ([\#69](https://github.com/viniciusoike/empresasbr/issues/69)).
- Fixed
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_download.md)
  to delete and download again files that are not ZIP files, damaged ZIP
  files and older versions of the same size.
- Fixed
  [`cnpj_add_cnpj()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_cnpj.md),
  which joined the remaining parts when one was `NA`. The `cnpj` is now
  `NA` ([\#64](https://github.com/viniciusoike/empresasbr/issues/64)).
- Fixed the missing country labels of `pais` codes without leading
  zeros, such as `23` for `023`
  ([\#68](https://github.com/viniciusoike/empresasbr/issues/68)).
- Changed
  [`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_labels.md)
  and
  [`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_estabelecimentos_full.md)
  to stop when a lookup table has a code in more than one row, instead
  of repeating rows
  ([\#67](https://github.com/viniciusoike/empresasbr/issues/67)).

### New features

- Added the `simples` table, with the companies in Simples Nacional and
  MEI, and
  [`cnpj_add_simples()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_simples.md)
  to add their options to lazy tables.
- Added the `regime_tributario` and `imunes_isentas` tables, from the
  ECF, and
  [`cnpj_add_regime()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_regime.md)
  to add the tax regime of a year to lazy tables. The `ecf` argument of
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_connect.md)
  and
  [`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_estabelecimentos_full.md)
  selects their snapshot.
- Added
  [`cnpj_example()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_example.md),
  the path of a small sample of real companies with invented partners,
  to try the query functions without a download
  ([\#90](https://github.com/viniciusoike/empresasbr/issues/90)). The
  examples of the query functions and the “Get started” vignette run on
  it ([\#93](https://github.com/viniciusoike/empresasbr/issues/93)).
- Added
  [`cnpj_cache()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_cache.md)
  to list the months and ECF snapshots on disk with their sizes, and
  [`cnpj_cache_clear()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_cache_clear.md)
  to delete them
  ([\#91](https://github.com/viniciusoike/empresasbr/issues/91)).
- Added the `cnae_secundaria_descricao` label to
  [`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_labels.md),
  for the result of
  [`cnpj_cnaes_secundarias()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_cnaes_secundarias.md)
  ([\#105](https://github.com/viniciusoike/empresasbr/issues/105)).

### Other changes

- Raised the minimum versions to R 4.2.0, dbplyr 2.6.0 and duckdb 1.5.5.
- Changed the `cnpj_add_*()` helpers to keep the columns that `x`
  already has, add the missing ones and stop when there is none to add
  ([\#66](https://github.com/viniciusoike/empresasbr/issues/66)).
- Changed
  [`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_estabelecimentos_full.md)
  and
  [`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_labels.md)
  to say how to get the lookup tables that are missing
  ([\#66](https://github.com/viniciusoike/empresasbr/issues/66)).
- Added the columns `table_complete`, `source_crc32` and `padded_codes`
  to the build manifest.
- Fixed
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  failing on files whose first record has a line break inside a field
  that differs from the line ending of the file
  ([\#70](https://github.com/viniciusoike/empresasbr/issues/70)).
- Fixed
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  leaving the temporary files of killed builds on disk
  ([\#69](https://github.com/viniciusoike/empresasbr/issues/69)).
- Fixed
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_download.md)
  to apply `max_tries` to the requests for the source listing.
- Fixed remote reads on machines without DuckDB’s httpfs extension,
  which the package now installs when a remote read needs it.
- Fixed queries and builds asking to create the folder `~/.duckdb` in
  interactive sessions
  ([\#111](https://github.com/viniciusoike/empresasbr/issues/111)).
- Fixed an empty `dir`, which used the root of the disk. It now stops
  with an error
  ([\#91](https://github.com/viniciusoike/empresasbr/issues/91)).

## empresasbr 0.1.0

- Added
  [`cnpj_months()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_months.md),
  [`cnpj_files()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_files.md)
  and
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_download.md)
  to list and download monthly files. Downloads run in parallel, resume
  partial files and check sizes against the source listing.
- Added
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  to convert a month to Zstandard Parquet, one file per ZIP, with a
  manifest of rows, dropped duplicates and MD5 checksums.
- Added
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_connect.md)
  and
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_tbl.md)
  for lazy queries of local builds or builds served over HTTP(S).
- Added
  [`cnpj_duplicates()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_duplicates.md)
  to return the rows whose key repeats in a month.
- Added
  [`cnpj_add_cnpj()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_cnpj.md),
  [`cnpj_add_ibge()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_ibge.md),
  [`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_labels.md),
  [`cnpj_cnaes_secundarias()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_cnaes_secundarias.md)
  and
  [`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_estabelecimentos_full.md)
  for derived columns and joins.
- Added the `empresasbr.cache_dir` option to set the download and build
  directory.
