# empresasbr 0.2.0

This is a new submission.

## Test environments

- Local: macOS aarch64, R 4.5.1, `R CMD check --as-cran` on the built tarball,
  with the vignettes and the PDF manual
- GitHub Actions: Ubuntu (R-devel, release and the previous release) and Windows
  (release)

## R CMD check results

0 errors | 0 warnings | 1 note

- The note says that this is a new submission.
- These URLs may return 403 Forbidden to automated requests. They open in a web
  browser.
  - <https://orcid.org/0009-0005-8015-9189>, the maintainer's ORCID record;
  - <https://viniciusoike.r-universe.dev/empresasbr>, the package's r-universe
    page;
  - <https://www.gov.br/receitafederal/dados/cnpj-metadados.pdf>, the
    documentation of the source files.
- CNPJ, ECF, Receita Federal and Simples Nacional are Brazilian names. The
  Description explains them.

## Examples

`cnpj_months()`, `cnpj_files()` and `cnpj_download()` read a government server,
and a month has several gigabytes. Their examples run only in interactive
sessions (`@examplesIf interactive()`). The other examples, the tests and the
vignettes use local data and run without internet access.

## Files written by the package

`cnpj_download()` and `cnpj_build()` write only when the user calls them. Their
default folder is `tools::R_user_dir("empresasbr", "cache")`. `cnpj_cache()` lists
its contents with their sizes, and `cnpj_cache_clear()` deletes them. The
examples, tests and vignettes write only to the temporary folder of the session.

DuckDB can keep extensions in `~/.duckdb`. The package never creates this folder.

## Example data

`inst/example` has a small sample of the public registry of companies. The
partners in it are invented, and contact data and street addresses are blank.
