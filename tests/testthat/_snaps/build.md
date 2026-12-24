# cnpj_build() reports rows and validation results

    Code
      invisible(cnpj_build("2026-09", tables = all_tables, dir = dir))
    Message
      i Converting 'Empresas0.zip' (1 of 10).
      i Converting 'Estabelecimentos0.zip' (2 of 10).
      i Converting 'Simples.zip' (3 of 10).
      i Converting 'Socios0.zip' (4 of 10).
      i Converting 'Cnaes.zip' (5 of 10).
      i Converting 'Motivos.zip' (6 of 10).
      i Converting 'Municipios.zip' (7 of 10).
      i Converting 'Naturezas.zip' (8 of 10).
      i Converting 'Paises.zip' (9 of 10).
      i Converting 'Qualificacoes.zip' (10 of 10).
      v Built 10 Parquet files in '<dir>/2026-09/parquet'.
      empresas: 1 file, 1 row
      estabelecimentos: 1 file, 1 row, 1 invalid date (33.33% of date values)
      simples: 1 file, 8 rows, 0 invalid dates (0.00% of date values)
      socios: 1 file, 1 row, 0 invalid dates (0.00% of date values)
      cnaes: 1 file, 1 row
      motivos: 1 file, 1 row
      municipios: 1 file, 1 row
      naturezas: 1 file, 1 row
      paises: 1 file, 1 row
      qualificacoes: 1 file, 1 row

# cnpj_build() stops when downloads are missing or incomplete

    Code
      cnpj_build("2026-08", tables = all_tables, dir = dir)
    Condition
      Error in `cnpj_build()`:
      ! Month "2026-08" has not been downloaded to '<dir>'.
      i Run `cnpj_download(month = "2026-08", tables = c("empresas", "estabelecimentos", "socios", "cnaes", "motivos", "municipios", "naturezas", "paises", "qualificacoes", "simples"))` first.

---

    Code
      cnpj_build("2026-09", tables = all_tables, dir = dir)
    Condition
      Error in `cnpj_build()`:
      ! 2 files are missing or incomplete: 'Cnaes.zip' and 'Paises.zip'.
      i Run `cnpj_download(month = "2026-09", tables = c("cnaes", "paises"))` to finish the download.

# cnpj_build() validates its arguments

    Code
      cnpj_build(dir = dir)
    Condition
      Error in `cnpj_build()`:
      ! `tables` is required.
      i Choose one or more of "empresas", "estabelecimentos", "socios", "cnaes", "motivos", "municipios", "naturezas", "paises", "qualificacoes", "simples", "regime_tributario", or "imunes_isentas".

---

    Code
      cnpj_build("2026-9", tables = "cnaes", dir = dir)
    Condition
      Error in `cnpj_build()`:
      ! `month` must be "latest" or a single month in "YYYY-MM" format.

---

    Code
      cnpj_build(tables = "clientes", dir = dir)
    Condition
      Error in `cnpj_build()`:
      ! `tables` must contain CNPJ table names.
      i Valid tables: "empresas", "estabelecimentos", "socios", "cnaes", "motivos", "municipios", "naturezas", "paises", "qualificacoes", "simples", "regime_tributario", and "imunes_isentas".

---

    Code
      cnpj_build(tables = "cnaes", dir = empty)
    Condition
      Error in `cnpj_build()`:
      ! No downloaded months in '<dir>'.
      i Run `cnpj_download()` first.

# NUL bytes are removed from text and counted

    Code
      manifest <- cnpj_build("2026-09", tables = "cnaes", dir = dir)
    Message
      i Converting 'Cnaes.zip' (1 of 1).
      v Built 1 Parquet file in '<dir>/2026-09/parquet'.
      cnaes: 1 file, 1 row
      i Dropped 2 NUL bytes from 'Cnaes.zip'.

# exact duplicates and blank key duplicates are dropped and counted

    Code
      manifest <- cnpj_build("2026-09", tables = "empresas", dir = dir)
    Message
      i Converting 'Empresas0.zip' (1 of 1).
      v Built 1 Parquet file in '<dir>/2026-09/parquet'.
      empresas: 1 file, 6 rows
      i Dropped 2 exact duplicate rows and 2 blank rows with a duplicated key from 'Empresas0.zip'.
    Condition
      Warning:
      "empresas" has 1 duplicated key (cnpj_basico).
      i Run `cnpj_duplicates("empresas")` to see the rows.

