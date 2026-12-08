# empresasbr 0.1.0

First release. It covers the CNPJ company registry.

* `cnpj_months()` and `cnpj_files()` list the published months and their
  files. `cnpj_download()` downloads the selected tables in parallel,
  resumes partial files and checks sizes against the source listing.
* `cnpj_build()` converts a downloaded month to Zstandard Parquet, one file
  per source archive. It streams each CSV out of its ZIP, drops NUL bytes,
  drops exact duplicate rows, resumes interrupted builds and
  writes a manifest with row counts and checksums.
* `cnpj_duplicates()` returns the rows whose key repeats in a month.
* `cnpj_connect()` and `cnpj_tbl()` query a built month as lazy dplyr
  tables, from the local cache or from any HTTP(S) host that serves the
  published layout.
* `cnpj_add_cnpj()`, `cnpj_add_ibge()`, `cnpj_add_labels()` and
  `cnpj_cnaes_secundarias()` add derived columns and tables without
  changing the Parquet files. `cnpj_estabelecimentos_full()` joins
  establishments with companies, IBGE codes and labels.
* The `empresasbr.cache_dir` option sets where downloads and builds live.
