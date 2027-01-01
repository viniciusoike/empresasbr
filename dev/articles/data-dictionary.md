# Data dictionary

The Receita Federal publishes the CNPJ tables each month. The last two
tables, `regime_tributario` and `imunes_isentas`, come from the ECF
files, which are not monthly. This page lists the columns of each table
as
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
writes them to Parquet. The cleaning rule is the only change the build
makes to a column. `none` keeps the source value, `decimal_comma` reads
numbers written with a decimal comma, `integer` reads whole numbers and
turns empty values into `NA`, and `invalid_date_to_null` turns invalid
dates into `NA`.

Two rules apply only to `imunes_isentas`. `date_dmy` reads dates written
as `dd/mm/yyyy` and turns any other value into `NA`. `pad_cnae` adds a
leading zero to codes of exactly six digits and keeps every other value.
The manifest counts the padded codes in `padded_codes`.

## empresas

One row per company, identified by the 8-digit `cnpj_basico`.

| Column                      | Type          | Cleaning      |
|:----------------------------|:--------------|:--------------|
| cnpj_basico                 | VARCHAR       | none          |
| razao_social                | VARCHAR       | none          |
| natureza_juridica           | VARCHAR       | none          |
| qualificacao_responsavel    | VARCHAR       | none          |
| capital_social              | DECIMAL(18,2) | decimal_comma |
| porte_empresa               | VARCHAR       | none          |
| ente_federativo_responsavel | VARCHAR       | none          |

## estabelecimentos

One row per establishment, head office or branch, identified by
`cnpj_basico`, `cnpj_ordem` and `cnpj_dv`.

| Column                    | Type    | Cleaning             |
|:--------------------------|:--------|:---------------------|
| cnpj_basico               | VARCHAR | none                 |
| cnpj_ordem                | VARCHAR | none                 |
| cnpj_dv                   | VARCHAR | none                 |
| matriz_filial             | VARCHAR | none                 |
| nome_fantasia             | VARCHAR | none                 |
| situacao_cadastral        | VARCHAR | none                 |
| data_situacao_cadastral   | DATE    | invalid_date_to_null |
| motivo_situacao_cadastral | VARCHAR | none                 |
| nome_cidade_exterior      | VARCHAR | none                 |
| pais                      | VARCHAR | none                 |
| data_inicio_atividades    | DATE    | invalid_date_to_null |
| cnae_fiscal               | VARCHAR | none                 |
| cnae_fiscal_secundaria    | VARCHAR | none                 |
| tipo_logradouro           | VARCHAR | none                 |
| logradouro                | VARCHAR | none                 |
| numero                    | VARCHAR | none                 |
| complemento               | VARCHAR | none                 |
| bairro                    | VARCHAR | none                 |
| cep                       | VARCHAR | none                 |
| uf                        | VARCHAR | none                 |
| municipio                 | VARCHAR | none                 |
| ddd1                      | VARCHAR | none                 |
| telefone1                 | VARCHAR | none                 |
| ddd2                      | VARCHAR | none                 |
| telefone2                 | VARCHAR | none                 |
| ddd_fax                   | VARCHAR | none                 |
| fax                       | VARCHAR | none                 |
| correio_eletronico        | VARCHAR | none                 |
| situacao_especial         | VARCHAR | none                 |
| data_situacao_especial    | DATE    | invalid_date_to_null |

## socios

One row per partner or shareholder of a company.

| Column                           | Type    | Cleaning             |
|:---------------------------------|:--------|:---------------------|
| cnpj_basico                      | VARCHAR | none                 |
| identificador_de_socio           | VARCHAR | none                 |
| nome_socio                       | VARCHAR | none                 |
| cnpj_cpf_socio                   | VARCHAR | none                 |
| qualificacao_socio               | VARCHAR | none                 |
| data_entrada_sociedade           | DATE    | invalid_date_to_null |
| pais                             | VARCHAR | none                 |
| representante_legal              | VARCHAR | none                 |
| nome_representante               | VARCHAR | none                 |
| qualificacao_representante_legal | VARCHAR | none                 |
| faixa_etaria                     | VARCHAR | none                 |

## cnaes

One row per CNAE economic activity code.

| Column    | Type    | Cleaning |
|:----------|:--------|:---------|
| codigo    | VARCHAR | none     |
| descricao | VARCHAR | none     |

## motivos

One row per reason for a registration status.

| Column    | Type    | Cleaning |
|:----------|:--------|:---------|
| codigo    | VARCHAR | none     |
| descricao | VARCHAR | none     |

## municipios

One row per municipality code used by the Receita Federal.

| Column    | Type    | Cleaning |
|:----------|:--------|:---------|
| codigo    | VARCHAR | none     |
| descricao | VARCHAR | none     |

## naturezas

One row per legal nature code.

| Column    | Type    | Cleaning |
|:----------|:--------|:---------|
| codigo    | VARCHAR | none     |
| descricao | VARCHAR | none     |

## paises

One row per country code.

| Column    | Type    | Cleaning |
|:----------|:--------|:---------|
| codigo    | VARCHAR | none     |
| descricao | VARCHAR | none     |

## qualificacoes

One row per qualification code for partners and legal representatives.

| Column    | Type    | Cleaning |
|:----------|:--------|:---------|
| codigo    | VARCHAR | none     |
| descricao | VARCHAR | none     |

## simples

One row per company that ever opted for Simples Nacional or MEI,
identified by `cnpj_basico`.

`opcao_simples` and `opcao_mei` are `S` for companies in the regime and
`N` for the others. A company marked `S` can have an exclusion date in
the future. In a few rows, the exclusion date falls one day before the
option date. The build keeps these values.

| Column                | Type    | Cleaning             |
|:----------------------|:--------|:---------------------|
| cnpj_basico           | VARCHAR | none                 |
| opcao_simples         | VARCHAR | none                 |
| data_opcao_simples    | DATE    | invalid_date_to_null |
| data_exclusao_simples | DATE    | invalid_date_to_null |
| opcao_mei             | VARCHAR | none                 |
| data_opcao_mei        | DATE    | invalid_date_to_null |
| data_exclusao_mei     | DATE    | invalid_date_to_null |

## regime_tributario

One row per company, year, SCP and tax regime in each source file. The
regime is the one declared in the ECF, the annual income tax return. The
table covers lucro real, lucro presumido and lucro arbitrado, with one
source file each.

`cnpj` is the full CNPJ with punctuation, as in `00.000.000/0000-00`.
Without the punctuation, its first eight characters match `cnpj_basico`
in the other tables. `cnpj_da_scp` is the CNPJ of the SCP, a silent
partnership run by the company. The source publishes it without leading
zeros. It is `0` when the return is for the company itself.
`quantidade_de_escrituracoes` counts the returns filed in the year with
that regime.

A company can have several rows in the same year.

- It files one return for itself and one for each SCP.
- A mixed regime, such as `LUCRO PRESUMIDO/REAL`, appears once in each
  source file it names.
- In a few cases, the source gives different regimes for the same
  company, year and SCP.

The build keeps all these rows. `cnpj_duplicates("regime_tributario")`
returns the rows that share `ano`, `cnpj` and `cnpj_da_scp`.

The source replaces the ECF files under the same names. The package
stores them in a snapshot, labelled with the month in which the source
last changed the files.

| Column                      | Type    | Cleaning |
|:----------------------------|:--------|:---------|
| ano                         | INTEGER | integer  |
| cnpj                        | VARCHAR | none     |
| cnpj_da_scp                 | VARCHAR | none     |
| forma_de_tributacao         | VARCHAR | none     |
| quantidade_de_escrituracoes | INTEGER | integer  |

## imunes_isentas

One row per return and period, for entities that are immune or exempt
from the income tax. The rows come from the ECF, as in
`regime_tributario`, and are stored in the same snapshot.

The two tables have different units. Here a row is one return, and it
covers the period from `dt_ini` to `dt_fin`. In `regime_tributario`, a
row is a company, year, SCP and regime, with the number of returns
filed. That table does not hold immune or exempt returns.

`cnpj`, `cod_scp`, `dt_ini` and `dt_fin` identify a row. A company can
have several rows in the same year.

- A special event, such as a merger or a partial spin-off, can split the
  year into periods. `sit_especial` names the event.
- A few companies file returns with different values of `forma_trib` in
  the same year.
- A company can file returns for its SCPs.

`cnpj` is the full CNPJ with punctuation. `cod_scp` is `0` when the
return is for the company itself. From 2017 on, any other value is the
CNPJ of the SCP, and some of these lost a leading zero. Before 2017, it
is a free code. The build does not pad it.

`razao_social` is the name on that return, so it can change between
years. The source removes accents and breaks some of them. `ASSOCIAÇÃO`
can appear as `ASSOCIAAAO` with two invisible control characters. The
build keeps the names as they are.

`tipo_entidade` is the label of `cod_tipo_entidade`. The source leaves
the label of code `16` empty. `f0000_ano` is the year of the return.

| Column            | Type    | Cleaning |
|:------------------|:--------|:---------|
| cnpj              | VARCHAR | none     |
| razao_social      | VARCHAR | none     |
| cod_scp           | VARCHAR | none     |
| dt_ini            | DATE    | date_dmy |
| dt_fin            | DATE    | date_dmy |
| forma_trib        | VARCHAR | none     |
| cod_tipo_entidade | VARCHAR | none     |
| tipo_entidade     | VARCHAR | none     |
| sit_especial      | VARCHAR | none     |
| cnae              | VARCHAR | pad_cnae |
| cod_nat           | VARCHAR | none     |
| f0000_ano         | INTEGER | integer  |

## Fixed codes

Three coded columns have no lookup table in the source. Their labels
come from the Receita Federal layout and ship with the package.

| Column             | Code | Label                    |
|:-------------------|:-----|:-------------------------|
| situacao_cadastral | 01   | NULA                     |
| situacao_cadastral | 02   | ATIVA                    |
| situacao_cadastral | 03   | SUSPENSA                 |
| situacao_cadastral | 04   | INAPTA                   |
| situacao_cadastral | 08   | BAIXADA                  |
| matriz_filial      | 1    | MATRIZ                   |
| matriz_filial      | 2    | FILIAL                   |
| porte_empresa      | 00   | NÃO INFORMADO            |
| porte_empresa      | 01   | MICRO EMPRESA            |
| porte_empresa      | 03   | EMPRESA DE PEQUENO PORTE |
| porte_empresa      | 05   | DEMAIS                   |

## Derived columns

The derived helpers add columns to lazy tables and leave the Parquet
files unchanged.
[`cnpj_add_cnpj()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_cnpj.md)
adds `cnpj`, the 14-digit CNPJ.
[`cnpj_add_ibge()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_ibge.md)
adds `municipio_ibge`, the 7-digit IBGE municipality code, which is `NA`
for codes without an IBGE equivalent, such as `9707` (abroad).
[`cnpj_add_labels()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_add_labels.md)
adds a `<column>_descricao` label after each coded column.

Identifiers stay character in the Parquet files and in every derived
column. This keeps the leading zeros of `cnpj_basico`, CEP and the
codes.
