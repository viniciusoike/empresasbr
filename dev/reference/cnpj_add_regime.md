# Add the tax regime of a year

Adds `regime_tributario`, the tax regime of each company in the year
`ano`, as the last column. The regime comes from the ECF, the annual
income tax return. The function reads the `regime_tributario` and
`imunes_isentas` tables.

## Usage

``` r
cnpj_add_regime(x, ano)
```

## Arguments

- x:

  A lazy table from
  [`cnpj_connect()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_connect.md)
  with a `cnpj_basico` column. Its connection must have the
  `regime_tributario` and `imunes_isentas` tables.
  [`cnpj_tbl()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_tbl.md)
  opens one table only, so its connection does not have both.

- ano:

  The year of the returns, as one whole number.

## Value

A lazy table with the added column.

## Details

The value is per company and year. The result has the same rows as `x`,
and all establishments of a company get the same value. The function
uses only the returns that a company filed for itself. It ignores the
returns of SCPs (silent partnerships).

Labels stay as the source writes them. Mixed regimes, such as
`LUCRO PRESUMIDO/REAL`, are labels of the source. If a company has
several labels in the year, the column has all of them in alphabetical
order, such as `ISENTO DO IRPJ; LUCRO PRESUMIDO`.

The function stops if `x` already has a `regime_tributario` column. To
add the regimes of two years, rename the first column before the second
call.

## Missing values

Companies without a return of their own in `ano` get `NA`. Companies in
Simples Nacional do not file the ECF, so they usually get `NA`.
[`cnpj_add_simples()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_simples.md)
adds the Simples option as of the month on the connection, which can
differ from the option in `ano`.

The source does not have every regime in every year. The table shows the
years in the source as of December 2026.

|                   |              |
|-------------------|--------------|
| Regime            | Years        |
| Lucro real        | 2016 to 2024 |
| Lucro arbitrado   | 2016 to 2024 |
| Lucro presumido   | 2019 to 2024 |
| Immune and exempt | 2015 to 2025 |

The function reads the years in the tables when you call it. It warns if
a regime of other years is missing from `ano`, and stops if `ano` has no
returns. The warning does not cover mixed regimes.

## Examples

``` r
if (FALSE) { # interactive()
con <- cnpj_connect()
dplyr::tbl(con, "empresas") |>
  cnpj_add_regime(2024) |>
  dplyr::count(regime_tributario) |>
  dplyr::collect()
DBI::dbDisconnect(con)
}
```
