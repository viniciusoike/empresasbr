# empresasbr

empresasbr downloads the open CNPJ company registry published by the Receita
Federal, converts it to Parquet with DuckDB, and exposes it as lazy dplyr
tables.

The package is in early development; see [ROADMAP.md](ROADMAP.md) for the
plan.

Downloading, converting to Parquet, lazy local queries and derived columns
work. A remote query can read the same published layout over HTTP(S); no
public host has been chosen yet.

```r
cnpj_months()
cnpj_files("2026-09")
cnpj_download(tables = c("empresas", "estabelecimentos"))
cnpj_build(tables = c("empresas", "estabelecimentos"))

establishments <- cnpj_tbl("estabelecimentos", month = "2026-09")
result <- establishments |>
  dplyr::filter(uf == "SP", situacao_cadastral == "02") |>
  dplyr::select(cnpj_basico, cnae_fiscal, uf) |>
  utils::head(10) |>
  dplyr::collect()
DBI::dbDisconnect(dbplyr::remote_con(establishments))

full <- cnpj_estabelecimentos_full(month = "2026-09")
result <- full |>
  dplyr::filter(uf == "AC", situacao_cadastral == "02") |>
  dplyr::select(cnpj, razao_social, cnae_fiscal_descricao, municipio_ibge) |>
  dplyr::collect()
DBI::dbDisconnect(dbplyr::remote_con(full))
```

`cnpj_download()` stores the ZIP files in a user cache directory, one
subdirectory per month. Set `options(empresasbr.cache_dir = "path")` to use
another directory. Running it again skips complete files and resumes
partial ones. `cnpj_build()` writes one Parquet file per ZIP under
`parquet/<table>/` in the same month directory, with a `manifest.csv`.
Queries need only the Parquet files and manifest; the source ZIPs can be
removed after a completed build. Rebuilding still requires the ZIPs. For
several lazy tables on one connection, use
`con <- cnpj_connect(month = "2026-09")`, then
`dplyr::tbl(con, "empresas")`, and disconnect `con` when finished.

Derived helpers add columns to lazy tables without changing the Parquet
files. `cnpj_add_cnpj()` adds the 14-digit CNPJ, `cnpj_add_ibge()` adds the
IBGE municipality code, and `cnpj_add_labels()` adds descriptions for coded
columns. `cnpj_cnaes_secundarias()` returns one row per secondary CNAE.
`cnpj_estabelecimentos_full()` combines them over establishments joined with
companies.

For remote reads, publish the month directory under a public HTTP(S) base
URL and pass it as `base_url` to `cnpj_tbl()` or `cnpj_connect()`. Remote
reads require an explicit month and a server that supports byte-range
requests. They fetch the manifest and the Parquet bytes needed by DuckDB;
they do not require downloading the source ZIPs.

See [source spike notes](docs/phase-0.md) for commands, source provenance and
measurement limits. Tests and package checks run without source network calls.
