# cnpjr

cnpjr downloads the open CNPJ company registry published by the Receita
Federal, converts it to Parquet with DuckDB, and exposes it as lazy dplyr
tables.

`cnpjr` is a working title. The package is in early development; see
[ROADMAP.md](ROADMAP.md) for the plan.

Downloading and converting to Parquet work; lazy queries are planned.

```r
cnpj_months()
cnpj_files("2026-09")
cnpj_download(tables = c("empresas", "estabelecimentos"))
cnpj_build(tables = c("empresas", "estabelecimentos"))
```

`cnpj_download()` stores the ZIP files in a user cache directory, one
subdirectory per month. Running it again skips complete files and resumes
partial ones. `cnpj_build()` writes one Parquet file per ZIP under
`parquet/<table>/` in the same month directory, with a `manifest.csv`.
See [source spike notes](docs/phase-0.md) for commands, source provenance and
measurement limits. Tests and package checks run without source network calls.
