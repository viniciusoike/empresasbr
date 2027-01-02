# List the files of a month

Lists the ZIP files published for one month, with their sizes in the
source listing. The ECF files are not monthly, so they do not appear
here.

## Usage

``` r
cnpj_files(month = "latest")
```

## Arguments

- month:

  A month in `YYYY-MM` format, or `"latest"` for the most recent
  release.

## Value

A data frame with one row per file and the columns `month`, `table`,
`file`, `size` (bytes) and `url`. `table` is `NA` for files that belong
to none of the package's tables.

## Examples

``` r
if (FALSE) { # interactive()
cnpj_files()
}
```
