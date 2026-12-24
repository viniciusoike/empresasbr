# Simples and ECF spike

Both sources parse cleanly with DuckDB. Simples is one row per
`cnpj_basico`, with `00000000` as its only date sentinel. ECF is close to one
row per CNPJ and year but not exactly: rows also repeat by SCP, by mixed tax
regime and, in a few cases, with conflicting regimes. The defects section
lists what the fixtures for #23 and #25 should reproduce.

Recorded on 2026-11-29 on an Apple M4 Pro with R 4.5.1, DuckDB 1.5.5 and
curl 8.7.1.
Simples comes from the `2026-11` folder. The ECF files carry no month; their
CSVs are dated 2026-01-15 inside the ZIPs.

## Commands

The scripts in [phase-6/](phase-6/) produced every number below. Downloads
and extracted CSVs stay outside the repository.

```sh
sh docs/phase-6/download.sh 2026-11 <dir>/dl
mkdir <dir>/csv && cd <dir>/csv
unzip -q ../dl/Simples.zip
for z in ../dl/entidades-*.zip; do unzip -q "$z"; done
# Bytes: lines, non-ASCII lines, NUL bytes, CRLF lines
export LC_ALL=C
for f in *; do wc -l < "$f"; grep -c '[^ -~	\r]' "$f"; \
  tr -dc '\000' < "$f" | wc -c; grep -c $'\r$' "$f"; done
cd ..
Rscript docs/phase-6/profile.R csv > profile-output.txt
Rscript docs/phase-6/followup.R csv > followup-output.txt
Rscript docs/phase-6/parquet.R csv
```

Raw outputs are in [profile-output.txt](phase-6/profile-output.txt) and
[followup-output.txt](phase-6/followup-output.txt). The four ECF
dictionaries are copied in [phase-6/](phase-6/), converted to UTF-8 with LF
line endings.

## Files

| ZIP | ZIP size | CSV inside | CSV size | Rows |
|---|---:|---|---:|---:|
| `Simples.zip` | 313,773,702 | `F.K03200$W.SIMPLES.CSV.D61114` | 3,233,720,448 | 51,328,896 |
| `entidades-imunes-e-isentas.zip` | 11,228,730 | `Imunes e Isentas.csv` | 78,594,597 | 1,846,324 |
| `entidades-lucro-arbitrado.zip` | 66,389 | `Lucro Arbitrado.csv` | 379,834 | 8,284 |
| `entidades-lucro-presumido.zip` | 37,913,801 | `Lucro Presumido 2019.csv` to `2024.csv` | 304,911,080 | 6,902,989 |
| `entidades-lucro-real.zip` | 11,063,921 | `Lucro Real.csv` | 72,175,871 | 1,846,953 |

Sizes are in bytes, and ECF row counts exclude the header. Downloading all
five ZIPs took about 10 minutes, almost all of it for Simples. Converting to
Zstandard Parquet took 3.7 seconds for Simples (189 MB) and 0.8 seconds for
all ECF files together (59 MB).

The ECF folder also holds `renuncia-irpj-csll-ecf.csv` and
`imunes-e-isentas-portaria-319/`. Neither belongs to the tax-regime tables,
and this spike did not inspect them.

## Simples

The file has no header, uses `;` as delimiter and quotes every field. All
3.2 GB are ASCII, with LF line endings and no NUL bytes. DuckDB parsed every
row into exactly seven fields with `strict_mode=true`. The columns follow the
Simples layout in `cnpj-metadados.pdf`.

| Column | Values |
|---|---|
| `cnpj_basico` | 8 digits, unique in all 51,328,896 rows |
| `opcao_simples` | `S` or `N` |
| `data_opcao_simples` | `YYYYMMDD`, 2007-07-01 to 2027-01-01 |
| `data_exclusao_simples` | `YYYYMMDD`, 2007-07-01 to 2026-12-31 |
| `opcao_mei` | `S` or `N` |
| `data_opcao_mei` | `YYYYMMDD`, 2009-07-01 to 2026-11-15 |
| `data_exclusao_mei` | `YYYYMMDD`, 2009-07-01 to 2026-12-31 |

No date is invalid once `00000000` is set aside. The file has no exact
duplicates and no alphanumeric `cnpj_basico`.

| `opcao_simples` | `opcao_mei` | Rows |
|---|---|---:|
| N | N | 24,995,035 |
| N | S | 464 |
| S | N | 8,487,337 |
| S | S | 17,846,060 |

The inner file name changes every month. `D61114` reads as 2026-11-14, one
day before the month's other files, so the build must match a pattern
instead of a fixed name.

## ECF tax regime

Each CSV has a header row, uses `,` as delimiter and has no quotes. All files
are ASCII with no NUL bytes. `Lucro Arbitrado.csv` alone ends lines with
CRLF. The dictionaries, in contrast, are ISO-8859-1 with CRLF line endings.
All nine CSVs share five columns.

| Column | Values |
|---|---|
| `ano` | Year of the bookkeeping, 2016 to 2024 |
| `cnpj` | Full CNPJ, punctuated as `00.000.000/0000-00` |
| `cnpj_da_scp` | CNPJ of the SCP (silent partnership), or `0` |
| `forma_de_tributacao` | Tax regime label |
| `quantidade_de_escrituracoes` | ECF returns filed that year with that regime, 1 to 9 |

Coverage differs by file. Lucro Real and Lucro Arbitrado run from 2016,
Imunes e Isentas from 2018 and Lucro Presumido from 2019, one CSV per year.
Lucro Presumido grew from 1,005,192 rows in 2019 to 1,364,896 in 2024.

ECF does not hold exactly one row per CNPJ and year. The 10,604,550 rows
hold 10,506,646 distinct `(ano, cnpj)` pairs and 10,602,814 distinct
`(ano, cnpj, cnpj_da_scp)` keys. Within a file,
`(ano, cnpj, cnpj_da_scp, forma_de_tributacao)` is unique. Three things
break the simpler keys.

- SCP rows. A company files one ECF for itself and one for each SCP it
  runs, so 100,472 rows have a non-zero `cnpj_da_scp`.
- Mixed regimes. A mixed label such as `LUCRO PRESUMIDO/REAL` appears in
  every file it names, as the dictionaries state. Across files, 1,568 keys
  repeat with the same label.
- Conflicting regimes. For 157 keys, the files give different labels for
  the same year, such as `ISENTO DO IRPJ` and `LUCRO PRESUMIDO`. Twenty of
  these sit within one file: 18 pairs of `IMUNE DE IRPJ` and
  `ISENTO DO IRPJ`, and 2 pairs of `LUCRO PRESUMIDO` and
  `LUCRO PRESUMIDO/REAL`.

Nearly every `cnpj` is a head office (order `0001`); 10,388 rows are not.
Six `cnpj_basico` values carry two different CNPJs in the same year.
The ECF files hold 2,827,911 distinct `cnpj_basico`, and 1,137,169 of them
also appear in the November Simples file.

## Defects for the fixtures

Simples:

- `00000000` stands for a missing date in all four date columns. Most
  frequent in `data_exclusao_simples` (25,501,029 rows) and
  `data_exclusao_mei` (30,983,866 rows).
- Dates later than the file date are legitimate. All 832,370 companies in
  Simples with an exclusion date are excluded in the future, as are all
  348,143 such MEIs, and 216 Simples options start in the future. Treat
  them as valid dates.
- Exclusion falls one day before the option in 3 Simples rows and 3 MEI
  rows, for example `63696552` with option 2025-11-17 and exclusion
  2025-11-16.
- 464 companies are MEI without being in Simples. Two of them,
  `70143041` and `70143042`, have `opcao_simples = N` and no Simples dates.
- The CSV holds no non-ASCII byte. It still declares no encoding, so the
  build should read it as ISO-8859-1 like the other CNPJ tables.

ECF:

- `cnpj` is punctuated. Joining to `empresas` needs the digits only, with
  `cnpj_basico` as the first eight.
- `cnpj_da_scp` lost its leading zeros: values have 3 to 14 digits
  (`596093000169` has 12), and `0` means no SCP.
- `Lucro Arbitrado.csv` uses CRLF line endings; the other CSVs use LF.
- The dictionaries disagree with the data labels. They list
  `IMUNE DO IRPJ` and `ISENTA DO IRPJ`, while the data says
  `IMUNE DE IRPJ` and `ISENTO DO IRPJ`.
- Dictionary field names carry trailing spaces (`cnpj_da_scp `).
- Mixed-regime rows repeat across files, and some keys carry conflicting
  regimes, as described above. The build should keep and report both cases.
- Lucro Presumido comes as one CSV per year in a single ZIP; the other
  regimes come as one CSV covering all years.
- The data carries no publication date. The only date is the file
  timestamp inside each ZIP.

## Imunes e Isentas changed on 2026-12-08

The source replaced `entidades-imunes-e-isentas.zip` after this spike, so
every measurement of that file above is out of date, including its share of
the ECF totals. The new file no longer has the five shared columns, and
`imunes_isentas` is its table. A full profile on 2026-12-24, with DuckDB 1.5.5
and R 4.5.1, gave the numbers below.

| | Spike (2026-11-29) | Profile (2026-12-24) |
|---|---|---|
| ZIP size | 11,228,730 bytes | 87,901,136 bytes |
| CSVs inside | `Imunes e Isentas.csv` | Six, `imunes-e-isentas-2015-2016.csv` to `imunes-e-isentas-2025.csv` |
| CSV size | 78,594,597 bytes | 539,526,468 bytes |
| Rows | 1,846,324 | 2,804,641 |
| Years | 2018 to 2024 | 2015 to 2025 |
| Delimiter | `,` | <code>&#124;</code> |
| Columns | The five shared columns | Twelve |

All six CSVs are valid UTF-8 with LF line endings, a header, no NUL bytes and
no quoted fields. A `"` is part of the name, and reading it as a quote changes
or breaks four rows.

| Column | Values |
|---|---|
| `cnpj` | Punctuated CNPJ; 466,197 distinct |
| `razao_social` | Name on the return, 1 to 255 characters |
| `cod_scp` | `0` in all but 146 rows |
| `dt_ini`, `dt_fin` | `dd/mm/yyyy`, 2015-01-01 to 2025-12-31, none invalid |
| `forma_trib` | `ISENTO DO IRPJ` (1,605,281 rows) or `IMUNE DE IRPJ` (1,199,360) |
| `cod_tipo_entidade` | `1` to `16` and `99` |
| `tipo_entidade` | Label of the code; empty for `16` (1,720 rows) |
| `sit_especial` | Ten labels; 2,792,701 rows are normal |
| `cnae` | 7 digits; 6 in 10,341 rows |
| `cod_nat` | 4 digits, 91 codes |
| `f0000_ano` | Year of `dt_ini` and `dt_fin` in every row |

One row is one return for one period. `(cnpj, cod_scp, dt_ini, dt_fin)` is
unique, and the file has no exact duplicates. `(f0000_ano, cnpj, cod_scp)`
repeats for 381 keys, almost always because the year is split into periods. In
26 of these keys, the regime also differs.

Defects:

- 10,341 values of `cnae` lost their leading zero. All of them match the
  `cnaes` table of 2026-11 once padded to seven digits.
- 656 names have control characters left by broken accents. Some damage looks
  like valid text, so no mechanical repair is safe.
- 803 names have a no-break space, mostly at the end.
- `cod_scp` holds a free code in the 70 non-zero rows of 2015 and 2016. From
  2017 on, the 76 non-zero values are valid CNPJs, and three of them lost a
  leading zero.

The ZIPs for Lucro Real, Lucro Presumido and Lucro Arbitrado still have the
sizes recorded above, and their dictionaries describe the same five columns.
The `regime_tributario` schema covers these three files only.
On 2026-12-24, the dictionaries were in the ECF folder itself, for example
`entidades-lucro-real-dicionario.csv`. The copy of
`entidades-imunes-e-isentas-dicionario.csv` in [phase-6/](phase-6/) describes
the old file.
