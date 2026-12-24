# conflicting Simples rows are kept, reported and returned

    Code
      manifest <- cnpj_build("2026-09", tables = "simples", dir = dir)
    Message
      i Converting 'Simples.zip' (1 of 1).
      v Built 1 Parquet file in '<dir>/2026-09/parquet'.
      simples: 1 file, 3 rows, 0 invalid dates (0.00% of date values)
    Condition
      Warning:
      "simples" has 1 duplicated key (cnpj_basico).
      i Run `cnpj_duplicates("simples")` to see the rows.

# cnpj_duplicates() rejects tables without a key

    Code
      cnpj_duplicates("socios")
    Condition
      Error in `cnpj_duplicates()`:
      ! "socios" has no key, so it cannot have duplicated keys.
      i The build drops its exact duplicate rows.

---

    Code
      cnpj_duplicates(c("empresas", "cnaes"))
    Condition
      Error in `cnpj_duplicates()`:
      ! `table` must name one CNPJ table.

# the build warns about duplicated keys in every keyed table

    Code
      invisible(cnpj_build("2026-09", tables = "estabelecimentos", dir = dir))
    Message
      i Converting 'Estabelecimentos0.zip' (1 of 2).
      i Converting 'Estabelecimentos1.zip' (2 of 2).
      v Built 2 Parquet files in '<dir>/2026-09/parquet'.
      estabelecimentos: 2 files, 2 rows, 2 invalid dates (33.33% of date values)
    Condition
      Warning:
      "estabelecimentos" has 1 duplicated key (cnpj_basico, cnpj_ordem, and cnpj_dv).
      i Run `cnpj_duplicates("estabelecimentos")` to see the rows.

