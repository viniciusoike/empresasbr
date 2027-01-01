# See what the cache holds

Lists the months and ECF snapshots stored on disk, with the size of
their ZIP and Parquet files.
[`cnpj_cache_clear()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cache_clear.md)
deletes them.

## Usage

``` r
cnpj_cache(dir = NULL)
```

## Arguments

- dir:

  Root directory used by
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md).
  `NULL` uses the same default as
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md).

## Value

A data frame of class `cnpj_cache` with one row per month and per ECF
snapshot. Months come first, and each group is in date order. The
columns are `source` (`"cnpj"` for months, `"ecf"` for snapshots),
`month`, `zip_bytes`, `parquet_bytes` and `path`. The data frame has no
rows if the directory has no files of the package or does not exist.

## Details

The sizes count only the files that
[`cnpj_cache_clear()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cache_clear.md)
can delete, so they leave out your own files. Symbolic links and the
files in linked folders count as zero bytes. `parquet_bytes` includes
the temporary files of killed builds.

## Examples

``` r
# A directory with a small file in the place of a downloaded ZIP.
dir <- tempfile("cache")
dir.create(file.path(dir, "2026-11"), recursive = TRUE)
writeLines("example", file.path(dir, "2026-11", "Cnaes.zip"))

cnpj_cache(dir)
#> Cache directory: /tmp/Rtmp0C8cdf/cache19151fa4bc2b
#>  source   month zip parquet
#>    cnpj 2026-11 8 B     0 B

unlink(dir, recursive = TRUE)
```
