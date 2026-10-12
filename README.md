# cnpjr

cnpjr downloads the open CNPJ company registry published by the Receita
Federal, converts it to Parquet with DuckDB, and exposes it as lazy dplyr
tables.

`cnpjr` is a working title. The package is in early development; see
[ROADMAP.md](ROADMAP.md) for the plan.

The download layer works; conversion to Parquet and lazy queries are planned.

```r
cnpj_months()
cnpj_files("2026-09")
cnpj_download(tables = c("empresas", "estabelecimentos"))
```

`cnpj_download()` stores the ZIP files in a user cache directory, one
subdirectory per month. Running it again skips complete files and resumes
partial ones.
See [source spike notes](docs/phase-0.md) for commands, source provenance and
measurement limits. Tests and package checks run without source network calls.
