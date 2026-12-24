# Data dictionary

The Receita Federal publishes the CNPJ tables each month. This page
lists the columns of each table as
[`cnpj_build()`](https://viniciusoike.github.io/empresasbr/dev/reference/cnpj_build.md)
writes them to Parquet. The cleaning rule is the only change the build
makes to a column. `none` keeps the source value, `decimal_comma` reads
numbers written with a decimal comma, and `invalid_date_to_null` turns
invalid dates into `NA`.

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
