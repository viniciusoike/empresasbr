# Delete months from the cache

Deletes the files that
[`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
and
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
stored for one month or ECF snapshot, or for all of them. The package
never deletes a month by itself.
[`cnpj_cache()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_cache.md)
shows what is on disk.

## Usage

``` r
cnpj_cache_clear(month, what = c("all", "zip"), source = NULL, dir = NULL)
```

## Arguments

- month:

  A month in `YYYY-MM` format, or `"all"`. There is no default, and
  `"latest"` is not accepted.

- what:

  `"all"` deletes everything the package stored. `"zip"` deletes only
  the ZIP files that
  [`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
  no longer needs.

- source:

  `"cnpj"` for months, `"ecf"` for ECF snapshots, or both. A month and a
  snapshot can have the same label. `NULL` selects only the month if
  `month` is a label, and both sources if `month` is `"all"`.

- dir:

  Root directory used by
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md).
  `NULL` uses the same default as
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md).

## Value

Invisibly, the number of bytes freed.

## Details

With `what = "zip"`, the function deletes only the ZIP files that
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
no longer needs. Queries still work, because they read the Parquet
files. A table keeps all its ZIP files, and a message says so, in the
following cases.

- One of its ZIP files is not converted yet, or was replaced after the
  build.

- One of its Parquet files is missing or damaged.

- Its build stopped before the last file.

To find these cases, the function reads the Parquet files, which can
take a while for a full month.

To build the month again, download the ZIP files first. The source keeps
only the current ECF files, so you cannot download the ZIP files of an
older snapshot again.

## What is deleted

The function deletes only files with the names that the package gives
them. Your own files stay, and so do the folders that hold them. A
message names the months that keep other files. `dir` itself also stays.

The Parquet files of a month go first, then its ZIP files, and its
`files.csv` and `manifest.csv` go last. If a file cannot be deleted, the
function stops and says what it already deleted. Call it again to delete
the rest.

A symbolic link to a file loses only the link. If the folder of a
selected month, or a folder of the package inside it, is a symbolic
link, the function stops and deletes nothing.

Files named `parquet/.tmp/previous-*.parquet` also stay, and the
function says so. They are previous versions that a build could not put
back in place, and each one can be the only copy.

## Builds and downloads in progress

If a build is using one of the selected months or snapshots, the
function stops and deletes nothing. It does not detect a download in
progress, so wait for downloads to finish.

## Examples

``` r
# A directory with small files in the place of a downloaded month.
dir <- tempfile("cache")
dir.create(file.path(dir, "2026-11"), recursive = TRUE)
writeLines("example", file.path(dir, "2026-11", "Cnaes.zip"))
writeLines("example", file.path(dir, "2026-11", "files.csv"))

# This keeps the ZIP file, because it is not converted to Parquet yet.
cnpj_cache_clear("2026-11", what = "zip", dir = dir)
#> ℹ Nothing to delete for month 2026-11 in /tmp/RtmpbX3C59/cache1a3d43544d62. Run `cnpj_cache()` to see what is on disk.
#> ℹ Kept 1 ZIP file that `cnpj_build()` still needs: 2026-11/Cnaes.zip. Build its table first, or use `what = "all"` to delete it.

cnpj_cache_clear("2026-11", dir = dir)
#> ✔ Deleted the files of month 2026-11 from /tmp/RtmpbX3C59/cache1a3d43544d62 (16 B).

unlink(dir, recursive = TRUE)
```
