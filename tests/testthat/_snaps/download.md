# cnpj_months() rejects a listing without months

    Code
      cnpj_months()
    Condition
      Error in `cnpj_months()`:
      ! The CNPJ source listing contains no monthly folders.

# cnpj_files() validates the month

    Code
      cnpj_files("2026-9")
    Condition
      Error in `cnpj_files()`:
      ! `month` must be "latest" or a single month in "YYYY-MM" format.

---

    Code
      cnpj_files(c("2026-08", "2026-09"))
    Condition
      Error in `cnpj_files()`:
      ! `month` must be "latest" or a single month in "YYYY-MM" format.

---

    Code
      cnpj_files("2020-01")
    Condition
      Error in `cnpj_files()`:
      ! Month "2020-01" is not available.
      i See `cnpj_months()` for the available months.

# cnpj_download() validates tables before network calls

    Code
      cnpj_download()
    Condition
      Error in `cnpj_download()`:
      ! `tables` is required.
      i Choose one or more of "empresas", "estabelecimentos", "socios", "cnaes", "motivos", "municipios", "naturezas", "paises", "qualificacoes", "simples", "regime_tributario", or "imunes_isentas".

---

    Code
      cnpj_download(tables = "clientes")
    Condition
      Error in `cnpj_download()`:
      ! `tables` must contain CNPJ table names.
      i Valid tables: "empresas", "estabelecimentos", "socios", "cnaes", "motivos", "municipios", "naturezas", "paises", "qualificacoes", "simples", "regime_tributario", and "imunes_isentas".

---

    Code
      cnpj_download(tables = character())
    Condition
      Error in `cnpj_download()`:
      ! `tables` must contain CNPJ table names.
      i Valid tables: "empresas", "estabelecimentos", "socios", "cnaes", "motivos", "municipios", "naturezas", "paises", "qualificacoes", "simples", "regime_tributario", and "imunes_isentas".

# cnpj_download() passes max_tries to the download loop

    Code
      cnpj_download(tables = "cnaes", max_tries = 0)
    Condition
      Error in `cnpj_download()`:
      ! `max_tries` must be a positive number.

# cnpj_download() stores files by month and skips complete ones

    Code
      files <- cnpj_download(tables = c("empresas", "cnaes"), dir = dir)
    Message
      i Skipping 1 complete file.
      i Downloading 2 files (225 B) to '<dir>/2026-09'.
      v Downloaded 2 files to '<dir>/2026-09'.

# cnpj_download() does not call curl when the month is complete

    Code
      cnpj_download(month = "2026-09", tables = "cnaes", dir = dir)
    Message
      v 1 file already complete in '<dir>/2026-09'.

# an invalid empresasbr.cache_dir option is rejected

    Code
      cnpj_cache_dir()
    Condition
      Error in `cnpj_cache_dir()`:
      ! The `empresasbr.cache_dir` option must be a single directory path.

# incomplete files resume on the next attempt

    Code
      cnpj_fetch(files, backoff = function(n) 0)
    Message
      i Downloading 3 files (335 B) to '<dir>'.
      ! 1 file incomplete; retrying (attempt 2 of 10).
      v Downloaded 3 files to '<dir>'.

# downloads fail after the last attempt and keep partial files

    Code
      cnpj_fetch(files, max_tries = 2, backoff = function(n) 0)
    Message
      i Downloading 3 files (335 B) to '<dir>'.
      ! 3 files incomplete; retrying (attempt 2 of 2).
    Condition
      Error in `cnpj_fetch()`:
      ! Could not download 3 files after 2 attempts: 'Empresas0.zip', 'Empresas1.zip', and 'Cnaes.zip'.
      i Partial files are kept; run `cnpj_download()` again to resume.

# files larger than the listing stop the download

    Code
      cnpj_fetch(files, backoff = function(n) 0)
    Condition
      Error in `cnpj_fetch()`:
      ! 1 file exceeds the size in the source listing: 'Empresas0.zip'.
      i The source may have replaced them. Delete the oversized files and download again.

