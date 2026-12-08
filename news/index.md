# Changelog

## empresasbr 0.1.0

First release. It covers the CNPJ company registry.

- [`cnpj_months()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_months.md)
  and
  [`cnpj_files()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_files.md)
  list the published months and their files.
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_download.md)
  downloads the selected tables in parallel, resumes partial files and
  checks sizes against the source listing.
- [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_build.md)
  converts a downloaded month to Zstandard Parquet, one file per source
  archive. It streams each CSV out of its ZIP, drops NUL bytes, drops
  exact duplicate rows, resumes interrupted builds and writes a manifest
  with row counts and checksums.
- [`cnpj_duplicates()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_duplicates.md)
  returns the rows whose key repeats in a month.
- [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_connect.md)
  and
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_tbl.md)
  query a built month as lazy dplyr tables, from the local cache or from
  any HTTP(S) host that serves the published layout.
- [`cnpj_add_cnpj()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_cnpj.md),
  [`cnpj_add_ibge()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_ibge.md),
  [`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_add_labels.md)
  and
  [`cnpj_cnaes_secundarias()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_cnaes_secundarias.md)
  add derived columns and tables without changing the Parquet files.
  [`cnpj_estabelecimentos_full()`](https://viniciusoike.github.io/empresasbr/reference/cnpj_estabelecimentos_full.md)
  joins establishments with companies, IBGE codes and labels.
- The `empresasbr.cache_dir` option sets where downloads and builds
  live.
