# Build Parquet files for a month

Converts the downloaded ZIP files of one month or ECF snapshot to
Zstandard Parquet, one Parquet file per source archive. Each archive is
checked with `unzip -t`, then its CSV is streamed out of the ZIP,
converted to UTF-8 in a temporary file and written to Parquet. The
temporary file is deleted before the next archive starts. ZIP files are
kept.

## Usage

``` r
cnpj_build(month = "latest", tables = NULL, dir = NULL, overwrite = FALSE)
```

## Arguments

- month:

  A month in `YYYY-MM` format, or `"latest"` for the most recent month
  downloaded to `dir`. For `regime_tributario` and `imunes_isentas`,
  `month` is a snapshot. Use `"latest"` to select them together with
  monthly tables.

- tables:

  One or more tables to build. See
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
  for the table names.

- dir:

  Root directory used by
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md).
  `NULL` uses the same default as
  [`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md).

- overwrite:

  If `TRUE`, rebuild Parquet files that already exist.

## Value

Invisibly, the manifest rows for the selected tables: a data frame with
the columns `month`, `table`, `source_file`, `source_bytes`,
`source_crc32`, `parquet_file` (relative to the Parquet directory),
`parquet_bytes`, `rows`, `invalid_dates`, `nul_bytes`, `duplicate_rows`,
`blank_rows`, `padded_codes`, `table_complete` and `md5`. `source_crc32`
is the CRC-32 of the CSV in the ZIP, in hexadecimal. For a ZIP with
several CSVs, it holds their values in the order of the ZIP, separated
by spaces. `source_crc32` and `padded_codes` are `NA` for files built
before these columns existed. `table_complete` is `TRUE` in the returned
rows, because the build finished. For ECF files, `month` holds the
snapshot.

## Details

The conversion keeps the source columns and values. It fixes only the
encoding, column types, invalid dates (which become `NA`), decimal
commas and CNAE codes that lost their leading zero in `imunes_isentas`,
and it drops NUL bytes, which some text fields use as padding.
Identifiers stay as character.

Within each ZIP file, rows that share a key lose two kinds of duplicate:
exact copies, and blank rows when the key also has a row that is not
blank. A row is blank when every column outside the key is empty, zero
or `NA`. All other rows that share a key are kept. `socios` has no key,
so only its exact copies are dropped.

Copies are compared as text, after the encoding is converted and NUL
bytes are dropped, and before dates, numbers and CNAE codes are
converted. Identical rows can therefore remain, because their source
text differed or because they come from different ZIP files. For
example, the dates `0`, `00000000` and empty in `simples` all become
`NA`.

Parquet files are written to `<dir>/<month>/parquet/<table>/`, next to a
`manifest.csv` with the source file, row count, number of invalid dates
and NUL bytes, dropped rows, padded codes, and the MD5 checksum of each
Parquet file. Files already in the manifest are skipped when their size
and checksum match and their source ZIP is unchanged. A ZIP replaced by
another of the same size is converted again, because the CRC-32 of its
CSV differs. Files built before the manifest recorded the CRC-32 skip
this comparison. Rebuilds keep the previous Parquet file until its
replacement is ready. After the build, the function reports rows per
table and the share of invalid dates, and warns about empty files and
duplicated keys.
[`cnpj_duplicates()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_duplicates.md)
returns those rows. If DuckDB cannot read the path of the Parquet files,
a warning names the tables whose keys were not checked.

If a build stops after it converts some files of a table,
`table_complete` is `FALSE` in all manifest rows of that table, and
queries do not read it. Call `cnpj_build()` again to convert the
remaining files and complete the table. If a build stops before it
converts any file of a table, the previous version stays available.

## Simultaneous builds

Only one build at a time can use the Parquet directory of a month or ECF
snapshot. If another R process is building there, `cnpj_build()` stops
with an error and changes nothing. Different months and snapshots can be
built at the same time, and queries work during a build. The build locks
the file `parquet/.lock`, which stays on disk and does not block later
builds.

A call for monthly and ECF tables runs two builds, one after the other.
If the second one stops, the first one stays complete.

A build that is killed can leave its temporary files in a folder named
`parquet/.tmp/build-*`. The next build deletes these folders, unless
`.tmp` is a symbolic link. It deletes nothing else in `.tmp`. Files
named `previous-*.parquet` are previous versions that a build could not
put back in place. Other folders come from older versions of the
package, and you can delete them if you need no file in them.

## ECF snapshots

`regime_tributario` and `imunes_isentas` are built from the ECF snapshot
that
[`cnpj_download()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_download.md)
stores in `<dir>/ecf/<YYYY-MM>/`. Their Parquet files and manifest go to
`<dir>/ecf/<YYYY-MM>/parquet/`. A ZIP can hold several CSV files, and
all of them go to the same Parquet file. The build stops if the header
of a CSV differs from the columns the package expects. Rows that repeat
a key in different ZIP files are kept.

In `imunes_isentas`, a six-digit `cnae` gets a leading zero, and
`padded_codes` counts these values. Names keep the broken accents of the
source.

## Examples

``` r
# Copy the source file of the sample to a temporary directory.
dir <- tempfile("cnpj")
month_dir <- file.path(dir, "2026-11")
dir.create(month_dir, recursive = TRUE)
sample_files <- file.path(
  cnpj_example(),
  "2026-11",
  c("Motivos.zip", "files.csv")
)
invisible(file.copy(sample_files, month_dir))

manifest <- cnpj_build(month = "2026-11", tables = "motivos", dir = dir)
#> ℹ Converting Motivos.zip (1 of 1).
#> ✔ Built 1 Parquet file in /tmp/RtmpkZLm4l/cnpj192d10ab3f12/2026-11/parquet.
#> motivos: 1 file, 63 rows
manifest[, c("month", "table", "parquet_file", "rows")]
#>     month   table            parquet_file rows
#> 1 2026-11 motivos motivos/motivos.parquet   63

unlink(dir, recursive = TRUE)
```
