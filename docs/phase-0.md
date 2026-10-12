# Source spike

The spike is an opt-in diagnostic, separate from the public API planned in
phases 2–4. It downloads one source archive and converts it to Zstandard
Parquet. Run it after installing the package and its suggested dependencies.
The spike also requires the `unzip` command for CRC integrity validation before
extraction. A failed integrity check or extraction warning stops conversion.

```r
pak::local_install(dependencies = TRUE)
```

```sh
Rscript tools/spike.R latest Estabelecimentos1.zip estabelecimentos spike-output
```

The manual **CNPJ source spike** GitHub Actions workflow runs the same
command on an Ubuntu runner and uploads CSV evidence. Phase 0 temporarily
triggered it on this PR to verify access before merging. Routine package
checks use offline fixtures. It does not publish registry data.
The output directory is ignored by Git and excluded from the package.
Archives and CSVs remain on disk for inspection; remove them when finished.
An existing Parquet output is protected from replacement.

## Source and schema provenance

The source configuration is centralized in `R/source.R`; ordered column
names, SQL types and cleaning rules are in `inst/schema.csv`.
The [official CNPJ share](https://arquivos.receitafederal.gov.br/index.php/s/YggdBLfdninEJX9)
is accessible through the broader public WebDAV share using the public token
in the [pinned reference configuration](https://github.com/msperlin/fetch-rf-data/blob/10aaf6d4cff32770915be3e7e8f9be3bdf6e0a60/config.toml).

Column order follows the [archived Receita Federal layout PDF](https://github.com/msperlin/fetch-rf-data/blob/10aaf6d4cff32770915be3e7e8f9be3bdf6e0a60/pdfs/cnpj-metadados.pdf).
The government PDF URL currently redirects to a login page. The PDF covers
empresas, estabelecimentos, socios and five lookup tables; `motivos` uses the
two-column layout from the reference configuration and published file.
The roadmap's nine-table scope excludes the separately published `Simples.zip`.

## Encoding and types

DuckDB 1.5.5 rejects Latin-1 input containing bytes in the 0x80–0x9F range.
The spike streams ISO-8859-1 bytes to UTF-8 before reading the CSV. It retains
those bytes as the corresponding Unicode control characters. It does not
reinterpret them as Windows-1252 punctuation or replace them with spaces.
Tests verify all 32 control characters, accents, embedded quotes and
multiline fields. This is an encoding fix, not free-text cleaning.

Every source field first enters DuckDB as `VARCHAR`. Identifier zeros,
empty text, telephone numbers, email addresses and names remain intact.
Invalid or sentinel dates become `NULL`; decimal commas become
`DECIMAL(18,2)`. CSV parsing is strict: records are not skipped or padded.
Conversion writes a temporary Parquet and publishes it only after success.

## Measurements and limits

Recorded on 2026-10-12 with R 4.5.1, DuckDB 1.5.5, httr2 1.2.2 and curl 8.0.0.

The latest confirmed month was `2026-09`, with folders back to `2023-05`.
Some PROPFIND requests returned HTTP 200 with an empty body. The listing
requires HTTP 207 and a parseable DAV multistatus with successful properties;
it retries transient failures up to five times and retains the final transport
error when those retries fail. An XML request body,
no-cache headers and a cache-busting query recovered valid listings, but
these observations do not identify the source of the intermittent failures.

The script records archive size, CSV size, transcoded size, Parquet size,
conversion time and a conservative bound for simultaneously retained files.
A full-month Parquet projection applies the observed Parquet/archive ratio
to the nine-table source archive total. It is an estimate: different tables
and partitions can have different compression ratios. DuckDB spill files and
other processes can increase disk use beyond the retained-file bound.

The spike retains DuckDB’s default 2 MB CSV record limit. A larger valid
record fails explicitly; record sizing should be revisited if a source shard
exceeds this bound.

### Local large-file result

The `2026-09/Estabelecimentos1.zip` run produced the following measurements.
Sizes are bytes, and conversion time includes streaming transcoding and
DuckDB COPY.

| Measurement | Result |
| --- | ---: |
| ZIP | 341,841,240 |
| CSV | 1,078,331,896 |
| UTF-8 CSV | 1,078,404,433 |
| Zstandard Parquet | 240,230,911 |
| Rows | 4,753,435 |
| Transcoding | 11.846 seconds |
| Total conversion | 15.133 seconds |
| Disk peak sampled every 0.1 seconds | 2,698,040,259 |
| Retained-file footprint bound | 2,738,808,480 |
| Nine-table monthly ZIP total | 7,450,898,470 |
| Projected monthly Parquet | about 5.24 GB (estimate) |

The initial download was intentionally interrupted after 18,724,672 bytes.
A second interrupted request reached 55,257,568 bytes with HTTP 206. The final
HTTP 206 request resumed from that offset and matched the listed ZIP size.
The ZIP passed extraction and the converted Parquet was read back successfully.
The sampled disk peak covers the run directory, including DuckDB files;
sampling can miss short-lived peaks. It is a local measurement, not a runner
measurement. Full-month Parquet size remains unmeasured.

### GitHub runner result

Two Ubuntu runner executions completed the same large-file spike. In the
[second successful run](https://github.com/viniciusoike/cnpjr/actions/runs/38204685401),
the interrupted request wrote 4,991,922 bytes; HTTP 206 resumed the remainder
and matched the 341,841,240-byte source listing. The conversion produced the
same 4,753,435 rows in 21.355 seconds and a 240,230,910-byte Parquet file.
The runner used R 4.6.1, DuckDB 1.5.6 and httr2 1.3.0. Parquet container bytes
need not match across versions or parallel runs.

A [later run](https://github.com/viniciusoike/cnpjr/actions/runs/38204925571/attempts/1)
failed because all five WebDAV attempts returned empty HTTP 200 responses.
This establishes that GitHub can reach and download the source, but access
is intermittent. It does not establish that geographic blocking is absent
for every runner or that monthly automation will be reliable.

The checked-in [local metrics](phase-0/local-metrics.csv),
[local download attempts](phase-0/local-download-attempts.csv),
[sampled disk peak](phase-0/local-disk-peak.csv),
[runner metrics](phase-0/ci-metrics.csv) and
[runner download attempts](phase-0/ci-download-attempts.csv)
contain sizes and timings, with no company records.
