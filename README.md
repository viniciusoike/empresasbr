# cnpjr

cnpjr downloads the open CNPJ company registry published by the Receita
Federal, converts it to Parquet with DuckDB, and exposes it as lazy dplyr
tables.

`cnpjr` is a working title. The package is in early development; see
[ROADMAP.md](ROADMAP.md) for the plan.

Phases 0 and 1 provide tested source schemas and an opt-in conversion spike.
The download and lazy-query public APIs remain planned work.
See [source spike notes](docs/phase-0.md) for commands, source provenance and
measurement limits. Tests and package checks run without source network calls.
