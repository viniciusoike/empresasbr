# Path to the example data

Returns the path of a small sample that ships with the package. Use it
as `dir` to try the query functions without a download. The directory
has the same layout as the cache, with the month `2026-11` and the ECF
snapshot `2026-12`.

## Usage

``` r
cnpj_example()
```

## Value

The path of the example directory, as a string.

## Details

The sample is for examples and tests, not for analysis. It has a few
hundred companies, chosen to show different legal natures, states and
tax regimes, so counts and shares say nothing about companies in Brazil.
São Paulo and Acre are overrepresented on purpose, because the examples
in the help pages filter on them, so counts by state do not describe the
country either. The six lookup tables are complete.

## Changes to the source data

The companies and their establishments are real, but the rows were
filtered and edited to leave out personal data.

- The partners in `socios` are invented, and so is the number of
  partners of each company. Names are `SOCIO FICTICIO` and a number, and
  the documents belong to no one.

- Email, phones, fax, postcode and street address are blank in
  `estabelecimentos`.

- There are no individual entrepreneurs, MEIs or natural persons.
  Companies are also left out if their name shares a word with the name
  of a partner, has a partner's initials or looks like the name of a
  person.

## Building from the example

`Motivos.zip` is the only source file in the sample. To try
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md),
copy it and `files.csv` to a `2026-11` folder in a directory of your own
and select `tables = "motivos"`.
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md),
[`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
and
[`cnpj_cache_clear()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cache_clear.md)
stop if `dir` is the example directory, because they write or delete
files.

## Examples

``` r
con <- cnpj_connect(dir = cnpj_example())
dplyr::tbl(con, "empresas") |>
  dplyr::count(natureza_juridica, sort = TRUE)
#> # A query:    ?? x 2
#> # Database:   DuckDB 2.0.1 [unknown@Linux 7.0.0-1024-azure:R 4.6.2/:memory:]
#> # Ordered by: desc(n)
#>    natureza_juridica     n
#>    <chr>             <dbl>
#>  1 2062                240
#>  2 3999                 65
#>  3 2054                 55
#>  4 1244                 20
#>  5 1333                 19
#>  6 2011                 16
#>  7 2038                 14
#>  8 1031                 11
#>  9 1023                  8
#> 10 1155                  3
#> 11 1325                  2
#> 12 1120                  2
#> 13 1309                  1
#> 14 1210                  1
#> 15 1112                  1
#> 16 1279                  1
#> 17 1104                  1
DBI::dbDisconnect(con, shutdown = TRUE)
```
