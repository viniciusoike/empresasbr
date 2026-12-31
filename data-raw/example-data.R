# Builds inst/example/, the small month that cnpj_example() returns. Run this
# script from the package root, after devtools::load_all(). It reads real files,
# which must already be built with cnpj_build(), selects companies, replaces or
# blanks personal data, writes one small ZIP per source file and builds those.
#
# The files ship to CRAN, whose archive is permanent. When a privacy rule cannot
# be checked for a company, the company is left out. The checks at the end stop
# the script before anything is copied to inst/example/.

# Settings ----------------------------------------------------------------

month <- "2026-11"
snapshot <- "2026-12"

data_dir <- "/Volumes/T7 Touch/bases-de-dados/empresasbr"
work_dir <- file.path(data_dir, "example-work-2026-12-31")

# The folder of each table: the source ZIPs, files.csv and `parquet/`.
lookup_dir <- file.path(data_dir, "cache", month)
input_dirs <- c(
  empresas = file.path(work_dir, "empresas", month),
  estabelecimentos = lookup_dir,
  socios = file.path(work_dir, "socios", month),
  simples = file.path(data_dir, "simples-test-2026-12-24", month),
  regime_tributario = file.path(
    data_dir,
    "ecf-test-2026-12-24",
    "ecf",
    snapshot
  ),
  imunes_isentas = file.path(work_dir, "ecf", "ecf", snapshot)
)
lookup_zips <- c(
  "Cnaes.zip",
  "Motivos.zip",
  "Municipios.zip",
  "Naturezas.zip",
  "Paises.zip",
  "Qualificacoes.zip"
)

output_dir <- file.path("inst", "example")
stage_dir <- file.path(work_dir, "stage")

# Companies per kind and state of the head office. Kinds are groups of legal
# natures. Individual entrepreneurs (2135) and natural persons (4xxx) are in
# none of them.
quotas <- utils::read.csv(
  text = "
kind,state,n
public,SP,15
public,AC,15
public,other,40
state_owned,SP,8
state_owned,AC,4
state_owned,other,18
corporation,SP,25
corporation,AC,5
corporation,other,25
association,SP,20
association,AC,15
association,other,30
limited,SP,85
limited,AC,55
limited,other,100
"
)

# Companies drawn per cell before the rules on names. A cell is a combination
# of kind, state, tax status, registration status and number of establishments.
pool_size <- 400
max_establishments <- 25

# A word that is more than this share as common in the names of people as in the
# names of companies counts as the name of a person.
max_person_share <- 0.1

# A name of a person with at least this many bearers also counts inside a longer
# word, unless that word is common in the names of companies.
min_bearers <- 20000
min_common <- 5000

# Words that turn `bairro` into an address.
address_words <- c(
  "RUA",
  "R",
  "AVENIDA",
  "AV",
  "RODOVIA",
  "ROD",
  "ESTRADA",
  "KM",
  "LOTE",
  "LT",
  "QUADRA",
  "QD",
  "FAZENDA",
  "FAZ",
  "SITIO",
  "CHACARA",
  "CONDOMINIO",
  "COND",
  "RESIDENCIAL",
  "EDIFICIO",
  "ED"
)

# Words that do not count when two names are compared.
particles <- c("DE", "DA", "DO", "DAS", "DOS", "D", "DI", "DEL", "E")
legal_forms <- c("LTDA", "SA", "ME", "EPP", "EIRELI")

# Companies left out after reading the names in the output, because a name
# looked like the name of a person.
excluded_companies <- c(
  "04552891",
  "61126041",
  "17281061",
  "12388147",
  "07466381",
  "23740560",
  "05800612",
  "64685477",
  "25103719",
  "00805240",
  "05976674",
  "48325066",
  "04599021",
  "14491620",
  "32826240",
  "33071116",
  "51489623",
  "10698885"
)

# Setup -------------------------------------------------------------------

if (!all(dir.exists(c(input_dirs, lookup_dir)))) {
  cli::cli_abort("Mount the drive with the source files and build them first.")
}

dir.create(work_dir, showWarnings = FALSE)
con <- DBI::dbConnect(
  suppressMessages(duckdb::duckdb()),
  config = list(temp_directory = file.path(work_dir, "duckdb-tmp"))
)

run_sql <- function(...) {
  return(invisible(DBI::dbExecute(con, paste0(...))))
}
read_sql <- function(...) {
  return(DBI::dbGetQuery(con, paste0(...)))
}
sql_list <- function(x) {
  return(paste0("('", paste(x, collapse = "', '"), "')"))
}

for (table in names(input_dirs)) {
  # The pattern skips the `._*` files that macOS writes on external drives.
  files <- list.files(
    file.path(input_dirs[[table]], "parquet", table),
    "^[^.].*[.]parquet$",
    full.names = TRUE
  )
  run_sql(
    "CREATE VIEW ",
    table,
    " AS SELECT *, parse_filename(filename, true) AS source_name",
    " FROM read_parquet(['",
    paste(files, collapse = "', '"),
    "'], hive_partitioning = false, filename = 'filename')"
  )
}

# The words of a name, in capitals and without accents. `S/A`, `S.A.` and `S A`
# are written as one word.
run_sql(
  "CREATE MACRO name_words(x) AS list_filter(string_split_regex(",
  "regexp_replace(upper(strip_accents(x)), '\\bS\\s*[./ ]\\s*A\\b', 'SA', 'g'),",
  " '[^A-Z0-9]+'), lambda w: w <> '')"
)

# Candidates --------------------------------------------------------------

run_sql(
  "CREATE TEMP TABLE kinds AS SELECT *, CASE
    WHEN natureza_juridica LIKE '1%' THEN 'public'
    WHEN natureza_juridica IN ('2011', '2038') THEN 'state_owned'
    WHEN natureza_juridica IN ('2046', '2054') THEN 'corporation'
    WHEN natureza_juridica = '2062' THEN 'limited'
    WHEN natureza_juridica = '3999' THEN 'association'
  END AS kind
  FROM empresas"
)

# Tax returns of both ECF tables, by company.
run_sql(
  "CREATE TEMP TABLE returns AS
  SELECT substr(regexp_replace(cnpj, '[^0-9]', '', 'g'), 1, 8) AS cnpj_basico,
    ano, cnpj, cnpj_da_scp AS scp, forma_de_tributacao AS regime,
    NULL AS cod_nat, 'lucro' AS origin
  FROM regime_tributario
  UNION ALL
  SELECT substr(regexp_replace(cnpj, '[^0-9]', '', 'g'), 1, 8),
    f0000_ano, cnpj, cod_scp, forma_trib, cod_nat, 'imunes'
  FROM imunes_isentas"
)
run_sql(
  "CREATE TEMP TABLE tax AS
  SELECT cnpj_basico,
    string_agg(DISTINCT regime, '; ' ORDER BY regime)
      FILTER (WHERE ano = 2024) AS regime_2024,
    bool_or(scp <> '0') AS has_scp,
    bool_or(coalesce(cod_nat, '') SIMILAR TO '2135|4[0-9]{3}') AS personal
  FROM returns GROUP BY cnpj_basico"
)
# Companies with two regimes for the same CNPJ and year.
run_sql(
  "CREATE TEMP TABLE conflicts AS
  SELECT DISTINCT cnpj_basico FROM (
    SELECT cnpj_basico FROM returns WHERE origin = 'lucro' AND scp = '0'
    GROUP BY cnpj_basico, cnpj, ano HAVING count(DISTINCT regime) > 1
  )"
)
run_sql(
  "CREATE TEMP TABLE offices AS
  SELECT cnpj_basico, count(*) AS establishments,
    count(*) FILTER (WHERE matriz_filial = '1') AS head_offices,
    any_value(uf) FILTER (WHERE matriz_filial = '1') AS uf,
    any_value(municipio) FILTER (WHERE matriz_filial = '1') AS municipio,
    any_value(situacao_cadastral)
      FILTER (WHERE matriz_filial = '1') AS situacao,
    bool_or(situacao_especial LIKE '%ESPOLIO%') AS estate,
    bool_or(
      list_has_any(name_words(bairro), ['",
  paste(address_words, collapse = "', '"),
  "']) OR regexp_matches(bairro, '[0-9]{3}|@')
    ) AS address_in_bairro
  FROM estabelecimentos
  WHERE cnpj_basico IN (SELECT cnpj_basico FROM kinds WHERE kind IS NOT NULL)
  GROUP BY cnpj_basico"
)
run_sql(
  "CREATE TEMP TABLE with_partners AS SELECT DISTINCT cnpj_basico FROM socios"
)

# One row per company of the five kinds, with one column per rule that needs no
# names. Former MEIs count as MEIs, because they were natural persons.
run_sql(
  "CREATE TEMP TABLE candidates AS
  SELECT k.cnpj_basico, k.kind, o.establishments,
    CASE WHEN o.uf IN ('SP', 'AC') THEN o.uf ELSE 'other' END AS state,
    CASE
      WHEN c.cnpj_basico IS NOT NULL THEN 'conflict'
      WHEN t.regime_2024 IS NOT NULL THEN t.regime_2024
      WHEN s.opcao_simples IS NOT NULL THEN 'simples ' || s.opcao_simples
      ELSE 'none'
    END AS tax_status,
    o.situacao = '02' AS active,
    CASE
      WHEN o.establishments = 1 THEN 'one'
      WHEN o.establishments <= 5 THEN 'few'
      ELSE 'many'
    END AS size,
    coalesce(o.head_offices = 1 AND o.establishments <= ",
  max_establishments,
  ", false) AS usable,
    s.cnpj_basico IS NOT NULL AND (
      s.opcao_mei <> 'N' OR s.data_opcao_mei IS NOT NULL
        OR s.data_exclusao_mei IS NOT NULL
    ) AS mei,
    coalesce(t.personal, false) AS personal_return,
    coalesce(t.has_scp, false) AS scp,
    k.kind <> 'public' AND p.cnpj_basico IS NULL AS no_partners,
    coalesce(o.estate, false) AS estate,
    coalesce(o.address_in_bairro, false) AS address_in_bairro
  FROM kinds k
  LEFT JOIN offices o USING (cnpj_basico)
  LEFT JOIN simples s USING (cnpj_basico)
  LEFT JOIN tax t USING (cnpj_basico)
  LEFT JOIN conflicts c USING (cnpj_basico)
  LEFT JOIN with_partners p USING (cnpj_basico)
  WHERE k.kind IS NOT NULL"
)

removed <- read_sql(
  "SELECT
    (SELECT count(*) FROM empresas
      WHERE natureza_juridica SIMILAR TO '2135|4[0-9]{3}') AS natural_person,
    count(*) FILTER (WHERE mei) AS mei,
    count(*) FILTER (WHERE personal_return) AS natural_person_in_ecf,
    count(*) FILTER (WHERE scp) AS silent_partnership,
    count(*) FILTER (WHERE no_partners) AS no_partners,
    count(*) FILTER (WHERE estate) AS estate_of_a_person,
    count(*) FILTER (WHERE address_in_bairro) AS address_in_bairro
  FROM candidates"
)

# The MD5 of the CNPJ root gives a fixed order that looks random.
run_sql(
  "CREATE TEMP TABLE pool AS
  SELECT *, md5('empresasbr' || cnpj_basico) AS draw
  FROM candidates
  WHERE usable AND NOT mei AND NOT personal_return AND NOT scp
    AND NOT no_partners AND NOT estate AND NOT address_in_bairro
  QUALIFY row_number() OVER (
    PARTITION BY kind, state, tax_status, active, size ORDER BY draw
  ) <= ",
  pool_size
)

# Rules on names ----------------------------------------------------------

# Every company, trade and tax-return name in the pool.
run_sql(
  "CREATE TEMP TABLE pool_names AS
  SELECT DISTINCT cnpj_basico, name FROM (
    SELECT cnpj_basico, razao_social AS name FROM empresas
    UNION ALL SELECT cnpj_basico, nome_fantasia FROM estabelecimentos
    UNION ALL SELECT
      substr(regexp_replace(cnpj, '[^0-9]', '', 'g'), 1, 8), razao_social
    FROM imunes_isentas
  )
  SEMI JOIN pool USING (cnpj_basico)
  WHERE name <> ''"
)
run_sql(
  "CREATE TEMP TABLE pool_words AS
  SELECT DISTINCT cnpj_basico, unnest(name_words(name)) AS word
  FROM pool_names"
)

# Words of the partners and their representatives, companies included.
run_sql(
  "CREATE TEMP TABLE partner_words AS
  SELECT DISTINCT cnpj_basico, word FROM (
    SELECT cnpj_basico,
      unnest(name_words(nome_socio || ' ' || coalesce(nome_representante, '')))
        AS word
    FROM socios SEMI JOIN pool USING (cnpj_basico)
  )
  WHERE word NOT IN ",
  sql_list(c(particles, legal_forms))
)

# A shared word also counts inside another word, as in `MARCELOTEC`, if it has
# four letters or more.
run_sql(
  "CREATE TEMP TABLE shares_word AS
  SELECT DISTINCT c.cnpj_basico
  FROM pool_words c JOIN partner_words p USING (cnpj_basico)
  WHERE c.word NOT IN ",
  sql_list(c(particles, legal_forms)),
  " AND (
    c.word = p.word
    OR (length(p.word) >= 4 AND contains(c.word, p.word))
    OR (length(c.word) >= 4 AND contains(p.word, c.word))
  )"
)

# How often each word is in the names of people (partners, representatives and
# individual entrepreneurs) and in the names of companies.
run_sql(
  "CREATE TEMP TABLE person_words AS
  SELECT word, count(*) AS n FROM (
    SELECT unnest(name_words(name)) AS word FROM (
      SELECT nome_socio AS name FROM socios
        WHERE identificador_de_socio <> '1'
      UNION ALL SELECT nome_representante FROM socios
      UNION ALL SELECT razao_social FROM empresas
        WHERE natureza_juridica SIMILAR TO '2135|4[0-9]{3}'
    )
  )
  GROUP BY word"
)
run_sql(
  "CREATE TEMP TABLE company_words AS
  SELECT word, count(*) AS n FROM (
    SELECT unnest(name_words(razao_social)) AS word FROM empresas
    WHERE natureza_juridica NOT SIMILAR TO '2135|4[0-9]{3}'
  )
  GROUP BY word"
)

# Names of people inside longer words, as in `FRIGOLIMA`.
run_sql(
  "CREATE TEMP TABLE compound_words AS
  WITH names AS (
    SELECT p.word FROM person_words p LEFT JOIN company_words c USING (word)
    WHERE length(p.word) >= 4 AND p.n >= ",
  min_bearers,
  " AND p.n > ",
  max_person_share,
  " * coalesce(c.n, 0)
  ), rare AS (
    SELECT DISTINCT w.word FROM pool_words w
    LEFT JOIN company_words c USING (word)
    WHERE coalesce(c.n, 0) < ",
  min_common,
  "
  )
  SELECT DISTINCT rare.word FROM rare JOIN names
    ON contains(rare.word, names.word)"
)

# Public bodies carry the name of their municipality, and many municipalities
# are named after people. Those words are allowed for public bodies only.
run_sql(
  "CREATE TEMP TABLE place_words AS
  SELECT DISTINCT p.cnpj_basico, unnest(name_words(m.descricao)) AS word
  FROM pool p JOIN offices o USING (cnpj_basico)
  JOIN read_parquet('",
  file.path(lookup_dir, "parquet", "municipios", "municipios.parquet"),
  "') m ON m.codigo = o.municipio
  WHERE p.kind = 'public'"
)

# A single letter is often the initial of a person.
run_sql(
  "CREATE TEMP TABLE person_like AS
  SELECT DISTINCT w.cnpj_basico
  FROM pool_words w
  LEFT JOIN person_words p USING (word)
  LEFT JOIN company_words c USING (word)
  ANTI JOIN place_words l
    ON l.cnpj_basico = w.cnpj_basico AND l.word = w.word
  WHERE w.word NOT IN ",
  sql_list(c(particles, legal_forms, "A", "O")),
  " AND (
    regexp_full_match(w.word, '[A-Z]')
    OR w.word IN (FROM compound_words)
    OR coalesce(p.n, 0) > ",
  max_person_share,
  " * coalesce(c.n, 0)
  )"
)

# Names with five digits or more can hold a CPF, a CNPJ or a phone number.
# Control characters are broken accents.
run_sql(
  "CREATE TEMP TABLE odd_name AS
  SELECT DISTINCT cnpj_basico FROM pool_names
  WHERE length(regexp_replace(name, '[^0-9]', '', 'g')) >= 5
    OR regexp_matches(name, '[\\x00-\\x1f\\x7f-\\x9f@]')"
)

removed_by_name <- read_sql(
  "SELECT count(*) AS pool,
    count(*) FILTER (WHERE cnpj_basico IN (FROM shares_word)) AS shared_word,
    count(*) FILTER (WHERE cnpj_basico IN (FROM person_like)) AS person_like,
    count(*) FILTER (WHERE cnpj_basico IN (FROM odd_name)) AS digits
  FROM pool"
)

# Selection ---------------------------------------------------------------

# Within each quota, companies are taken in turns from the cells, so rare tax
# regimes appear next to common ones. The factors make some cells come up more or
# less often.
run_sql(
  "CREATE TEMP TABLE allowed AS
  SELECT *, row_number() OVER (
    PARTITION BY kind, state, tax_status, active, size ORDER BY draw
  ) AS turn
  FROM pool
  WHERE cnpj_basico NOT IN (FROM shares_word)
    AND cnpj_basico NOT IN (FROM person_like)
    AND cnpj_basico NOT IN (FROM odd_name)
    AND cnpj_basico NOT IN ",
  sql_list(c("", excluded_companies))
)
duckdb::duckdb_register(con, "quotas", quotas)
run_sql(
  "CREATE TEMP TABLE selection AS
  SELECT a.* FROM allowed a JOIN quotas q USING (kind, state)
  QUALIFY row_number() OVER (
    PARTITION BY kind, state
    ORDER BY turn * (CASE WHEN active THEN 1 ELSE 3 END)
      * (CASE size WHEN 'many' THEN 3 ELSE 1 END)
      * (CASE
        WHEN tax_status = 'simples S' THEN 0.4
        WHEN tax_status LIKE '%/%' OR tax_status = 'LUCRO ARBITRADO' THEN 2
        ELSE 1
      END), draw
  ) <= q.n"
)
companies <- read_sql(
  "SELECT * EXCLUDE (draw, turn, usable) FROM selection ORDER BY cnpj_basico"
)

# Source rows -------------------------------------------------------------

# The columns are written as text, in the format of the source.
source_date <- function(column, missing) {
  return(paste0(
    "coalesce(strftime(",
    column,
    ", '%Y%m%d'), '",
    missing,
    "') AS ",
    column
  ))
}

rows <- list()
rows$empresas <- read_sql(
  "SELECT source_name, cnpj_basico, razao_social, natureza_juridica,
    qualificacao_responsavel,
    replace(CAST(capital_social AS VARCHAR), '.', ',') AS capital_social,
    porte_empresa, ente_federativo_responsavel
  FROM empresas SEMI JOIN selection USING (cnpj_basico)
  ORDER BY cnpj_basico"
)
rows$estabelecimentos <- read_sql(
  "SELECT source_name, cnpj_basico, cnpj_ordem, cnpj_dv, matriz_filial,
    nome_fantasia, situacao_cadastral, ",
  source_date("data_situacao_cadastral", ""),
  ", motivo_situacao_cadastral, nome_cidade_exterior, pais, ",
  source_date("data_inicio_atividades", ""),
  ", cnae_fiscal, cnae_fiscal_secundaria,
    '' AS tipo_logradouro, '' AS logradouro, '' AS numero, '' AS complemento,
    bairro, '' AS cep, uf, municipio, '' AS ddd1, '' AS telefone1, '' AS ddd2,
    '' AS telefone2, '' AS ddd_fax, '' AS fax, '' AS correio_eletronico,
    situacao_especial, ",
  source_date("data_situacao_especial", ""),
  " FROM estabelecimentos SEMI JOIN selection USING (cnpj_basico)
  ORDER BY cnpj_basico, cnpj_ordem, cnpj_dv"
)
rows$simples <- read_sql(
  "SELECT source_name, cnpj_basico, opcao_simples, ",
  source_date("data_opcao_simples", "00000000"),
  ", ",
  source_date("data_exclusao_simples", "00000000"),
  ", opcao_mei, ",
  source_date("data_opcao_mei", "00000000"),
  ", ",
  source_date("data_exclusao_mei", "00000000"),
  " FROM simples SEMI JOIN selection USING (cnpj_basico)
  ORDER BY cnpj_basico"
)
rows$regime_tributario <- read_sql(
  "SELECT source_name, CAST(ano AS VARCHAR) AS ano, cnpj, cnpj_da_scp,
    forma_de_tributacao,
    CAST(quantidade_de_escrituracoes AS VARCHAR) AS quantidade_de_escrituracoes
  FROM regime_tributario
  WHERE substr(regexp_replace(cnpj, '[^0-9]', '', 'g'), 1, 8)
    IN (SELECT cnpj_basico FROM selection)
  ORDER BY ano, cnpj, forma_de_tributacao"
)
rows$imunes_isentas <- read_sql(
  "SELECT source_name, cnpj, razao_social, cod_scp,
    strftime(dt_ini, '%d/%m/%Y') AS dt_ini,
    strftime(dt_fin, '%d/%m/%Y') AS dt_fin,
    forma_trib, cod_tipo_entidade, tipo_entidade, sit_especial, cnae, cod_nat,
    CAST(f0000_ano AS VARCHAR) AS f0000_ano
  FROM imunes_isentas
  WHERE substr(regexp_replace(cnpj, '[^0-9]', '', 'g'), 1, 8)
    IN (SELECT cnpj_basico FROM selection)
  ORDER BY f0000_ano, cnpj, dt_ini"
)

# Invented partners -------------------------------------------------------

# Nothing here comes from the real partners, not even how many there are. The
# codes are codes of the lookup tables.
set.seed(90, kind = "Mersenne-Twister", sample.kind = "Rejection")

masked_cpf <- function(n) {
  letters <- matrix(sample(LETTERS, 6 * n, replace = TRUE), nrow = n)
  return(paste0("***", apply(letters, 1, paste, collapse = ""), "**"))
}

cnpj_check_digits <- function(base) {
  digits <- as.integer(strsplit(base, "")[[1]])
  weights <- c(6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2)
  first <- (11 - sum(digits * weights[-1]) %% 11) %% 11 %% 10
  second <- (11 - sum(c(digits, first) * weights) %% 11) %% 11 %% 10
  return(first * 10 + second)
}

# CNPJs with a root that no company has, and with wrong check digits.
invented_cnpj <- function(n) {
  roots <- sprintf("%08d", sample.int(99999999L, 10 * n))
  used <- read_sql(
    "SELECT DISTINCT cnpj_basico FROM empresas WHERE cnpj_basico IN ",
    sql_list(roots)
  )$cnpj_basico
  base <- paste0(utils::head(setdiff(roots, used), n), "0001")
  right <- vapply(base, cnpj_check_digits, numeric(1), USE.NAMES = FALSE)
  return(sprintf("%s%02d", base, as.integer((right + 37) %% 100)))
}

pick <- function(x, n) {
  return(x[sample.int(length(x), n, replace = TRUE)])
}

with_partners <- companies[companies$kind != "public", ]
partners <- with_partners[
  rep(
    seq_len(nrow(with_partners)),
    sample(1:4, nrow(with_partners), replace = TRUE, prob = c(4, 4, 2, 1))
  ),
  c("cnpj_basico", "kind")
]
n <- nrow(partners)
is_limited <- partners$kind == "limited"
# 1 is a company, 2 a person and 3 a partner abroad.
type <- ifelse(
  is_limited,
  sample(c("1", "2", "3"), n, replace = TRUE, prob = c(10, 85, 5)),
  "2"
)
# A partner that is a company or lives abroad always has a representative.
represented <- type != "2" | stats::runif(n) < 0.05

role <- ifelse(
  is_limited,
  pick(c("49", "49", "22", "05"), n),
  ifelse(
    partners$kind == "association",
    pick(c("16", "16", "10", "54"), n),
    pick(c("10", "10", "08", "16"), n)
  )
)
role[type == "1"] <- "22"
role[type == "3"] <- "38"

opened <- rows$estabelecimentos |>
  dplyr::filter(matriz_filial == "1") |>
  dplyr::pull(data_inicio_atividades, name = cnpj_basico)
opened <- as.Date(opened[partners$cnpj_basico], "%Y%m%d")
last_entry <- as.Date(paste0(month, "-01")) - 1
entered <- opened + floor(stats::runif(n) * as.numeric(last_entry - opened))

document <- masked_cpf(n)
document[type == "1"] <- invented_cnpj(sum(type == "1"))

rows$socios <- data.frame(
  source_name = sub(
    "empresas",
    "socios",
    rows$empresas$source_name[
      match(partners$cnpj_basico, rows$empresas$cnpj_basico)
    ]
  ),
  cnpj_basico = partners$cnpj_basico,
  identificador_de_socio = type,
  nome_socio = paste("SOCIO FICTICIO", seq_len(n)),
  cnpj_cpf_socio = document,
  qualificacao_socio = role,
  data_entrada_sociedade = format(entered, "%Y%m%d"),
  pais = ifelse(type == "3", pick(c("249", "607", "063"), n), ""),
  representante_legal = ifelse(represented, masked_cpf(n), "***000000**"),
  nome_representante = ifelse(
    represented,
    paste("REPRESENTANTE FICTICIO", seq_len(n)),
    ""
  ),
  qualificacao_representante_legal = ifelse(
    represented,
    pick(c("05", "17"), n),
    "00"
  ),
  faixa_etaria = ifelse(
    type == "1",
    "0",
    as.character(sample(3:9, n, replace = TRUE))
  )
)

# Small ZIPs --------------------------------------------------------------

quote_fields <- function(x) {
  return(paste0("\"", gsub("\"", "\"\"", x, fixed = TRUE), "\""))
}

# The lines of a CSV in the layout of the source.
csv_lines <- function(dat, table) {
  entry <- cnpj_table_config(table)
  dat[] <- lapply(dat, function(x) {
    x <- ifelse(is.na(x), "", x)
    return(if (nzchar(entry$quote)) quote_fields(x) else x)
  })
  lines <- do.call(paste, c(unname(dat), sep = entry$delimiter))
  if (entry$header) {
    lines <- c(paste(names(dat), collapse = entry$delimiter), lines)
  }
  return(lines)
}

write_csv_bytes <- function(lines, path, encoding, line_ending) {
  text <- iconv(enc2utf8(lines), "UTF-8", encoding)
  if (anyNA(text)) {
    cli::cli_abort("{.file {basename(path)}} has text outside {encoding}.")
  }
  output <- file(path, "wb")
  on.exit(close(output))
  writeLines(text, output, sep = line_ending, useBytes = TRUE)
  return(invisible(path))
}

# Splits the rows of an ECF ZIP into its CSVs. `year` is the year of each row.
rows_of_csv <- function(csv, year) {
  years <- as.integer(regmatches(csv, gregexpr("[0-9]{4}", csv))[[1]])
  if (length(years) == 0L) {
    return(rep(TRUE, length(year)))
  }
  return(year >= min(years) & year <= max(years))
}

write_small_zip <- function(source_zip, dat, table, output_dir) {
  encoding <- cnpj_table_config(table)$encoding
  csvs <- utils::unzip(source_zip, list = TRUE)$Name
  csv_dir <- tempfile("csv-", tmpdir = tempdir())
  dir.create(csv_dir)
  on.exit(unlink(csv_dir, recursive = TRUE))
  written <- 0
  for (csv in csvs) {
    keep <- rep(TRUE, nrow(dat))
    if (length(csvs) > 1L) {
      keep <- rows_of_csv(csv, as.integer(dat[[grep("ano$", names(dat))]]))
    }
    written <- written + sum(keep)
    # Lucro Arbitrado is the only source file with CRLF line endings.
    line_ending <- if (grepl("Arbitrado", csv)) "\r\n" else "\n"
    path <- file.path(csv_dir, csv)
    write_csv_bytes(csv_lines(dat[keep, ], table), path, encoding, line_ending)
    # A fixed time makes the ZIP the same in every run.
    Sys.setFileTime(path, as.POSIXct("2026-11-15 12:00:00"))
  }
  if (written != nrow(dat) || nrow(dat) == 0L) {
    cli::cli_abort(
      "{.file {basename(source_zip)}} has {nrow(dat)} row{?s}, and {written} {?was/were} written."
    )
  }
  zip <- file.path(
    normalizePath(output_dir),
    basename(source_zip)
  )
  status <- utils::zip(zip, file.path(csv_dir, csvs), flags = "-9Xjq")
  if (status != 0L) {
    cli::cli_abort("Could not write {.file {basename(zip)}}.")
  }
  return(invisible(zip))
}

unlink(stage_dir, recursive = TRUE)
month_dir <- file.path(stage_dir, month)
ecf_dir <- file.path(stage_dir, "ecf", snapshot)
dir.create(month_dir, recursive = TRUE)
dir.create(ecf_dir, recursive = TRUE)

ecf_tables <- c("regime_tributario", "imunes_isentas")
for (table in names(rows)) {
  by_file <- split(
    rows[[table]][names(rows[[table]]) != "source_name"],
    rows[[table]]$source_name
  )
  pattern <- cnpj_table_config(table)$file_patterns[[table]]
  source_zips <- list.files(input_dirs[[table]], pattern, full.names = TRUE)
  for (source_zip in source_zips) {
    name <- tolower(sub("[.]zip$", "", basename(source_zip)))
    if (!name %in% names(by_file)) {
      cli::cli_abort(
        "The sample has no rows of {.file {basename(source_zip)}}."
      )
    }
    write_small_zip(
      source_zip,
      by_file[[name]],
      table,
      if (table %in% ecf_tables) ecf_dir else month_dir
    )
  }
}
file.copy(file.path(lookup_dir, lookup_zips), month_dir)

# The listing that cnpj_download() writes, with the sizes of the small ZIPs.
listing <- utils::read.csv(file.path(input_dirs[["empresas"]], "files.csv"))
listing$size <- file.size(file.path(month_dir, listing$file))
utils::write.csv(listing, file.path(month_dir, "files.csv"), row.names = FALSE)

ecf_listing <- utils::read.csv(
  file.path(input_dirs[["regime_tributario"]], "files.csv")
)
is_imunes <- ecf_listing$file == "entidades-imunes-e-isentas.zip"
ecf_listing$table[is_imunes] <- "imunes_isentas"
ecf_listing <- ecf_listing[!is.na(ecf_listing$table), ]
ecf_listing$size <- file.size(file.path(ecf_dir, ecf_listing$file))
utils::write.csv(
  ecf_listing,
  file.path(ecf_dir, "files.csv"),
  row.names = FALSE
)

cnpj_build(month, unique(listing$table), dir = stage_dir)
cnpj_build(snapshot, ecf_tables, dir = stage_dir)

# Checks ------------------------------------------------------------------

# These read the files that were just built. They cover what the shipped files
# cannot show, so the tests of the package cannot repeat them.
stop_if_any <- function(offenders, rule) {
  if (length(offenders) > 0L) {
    cli::cli_abort(c(
      rule,
      x = "Broken by {length(offenders)} compan{?y/ies}: {.val {offenders}}."
    ))
  }
  return(invisible(NULL))
}

built_con <- cnpj_connect(month, dir = stage_dir, ecf = snapshot)
built <- lapply(
  stats::setNames(nm = c(names(rows), "qualificacoes", "paises")),
  function(table) dplyr::collect(dplyr::tbl(built_con, table))
)
DBI::dbDisconnect(built_con, shutdown = TRUE)
roots <- built$empresas$cnpj_basico

# Written again in R, so an error in the SQL rule does not hide itself.
split_words <- function(x) {
  x <- toupper(iconv(x, "UTF-8", "ASCII//TRANSLIT"))
  x <- gsub("\\bS\\s*[./ ]\\s*A\\b", "SA", x)
  # macOS writes accents as punctuation, as in `JOS'E`.
  x <- gsub("['`^~\"]", "", x)
  words <- unlist(strsplit(x, "[^A-Z0-9]+"))
  return(setdiff(words, c("", particles, legal_forms)))
}
real_partners <- read_sql(
  "SELECT cnpj_basico, nome_socio, nome_representante FROM socios
  WHERE cnpj_basico IN ",
  sql_list(roots)
)
company_names <- rbind(
  data.frame(
    root = built$empresas$cnpj_basico,
    name = built$empresas$razao_social
  ),
  data.frame(
    root = built$estabelecimentos$cnpj_basico,
    name = built$estabelecimentos$nome_fantasia
  ),
  data.frame(
    root = substr(gsub("[^0-9]", "", built$imunes_isentas$cnpj), 1, 8),
    name = built$imunes_isentas$razao_social
  )
)
shares_word <- vapply(
  roots,
  function(root) {
    partner <- real_partners[real_partners$cnpj_basico == root, ]
    names <- c(partner$nome_socio, partner$nome_representante)
    own <- split_words(company_names$name[company_names$root == root])
    return(length(intersect(own, split_words(names))) > 0L)
  },
  logical(1)
)
stop_if_any(roots[shares_word], "A company shares a word with a partner.")

unchecked <- built$empresas$cnpj_basico[
  !startsWith(built$empresas$natureza_juridica, "1") &
    !roots %in% real_partners$cnpj_basico
]
stop_if_any(unchecked, "A company has no real partners to compare with.")

invented <- built$socios$cnpj_cpf_socio
invented <- substr(invented[grepl("^[0-9]{14}$", invented)], 1, 8)
taken <- read_sql(
  "SELECT DISTINCT cnpj_basico FROM empresas WHERE cnpj_basico IN ",
  sql_list(invented)
)$cnpj_basico
stop_if_any(taken, "An invented CNPJ has the root of a real company.")

leaked <- built$socios$cnpj_basico[
  !grepl("^SOCIO FICTICIO [0-9]+$", built$socios$nome_socio) |
    !grepl(
      "^(REPRESENTANTE FICTICIO [0-9]+)?$",
      built$socios$nome_representante
    )
]
stop_if_any(leaked, "A row of `socios` has a name that is not invented.")

unknown <- built$socios$cnpj_basico[
  !built$socios$qualificacao_socio %in% built$qualificacoes$codigo |
    !built$socios$qualificacao_representante_legal %in%
      built$qualificacoes$codigo |
    !built$socios$pais %in% c("", built$paises$codigo)
]
stop_if_any(unknown, "A row of `socios` has a code that no lookup table has.")

# The other columns must keep the values of the source.
edited <- c(
  "tipo_logradouro",
  "logradouro",
  "numero",
  "complemento",
  "cep",
  "ddd1",
  "telefone1",
  "ddd2",
  "telefone2",
  "ddd_fax",
  "fax",
  "correio_eletronico"
)
for (table in setdiff(names(rows), "socios")) {
  dat <- as.data.frame(built[[table]])
  keep <- setdiff(names(dat), edited)
  duckdb::duckdb_register(con, "built_rows", dat[keep])
  columns <- paste(keep, collapse = ", ")
  changed <- read_sql(
    "SELECT count(*) AS n FROM (SELECT ",
    columns,
    " FROM built_rows EXCEPT ALL SELECT ",
    columns,
    " FROM ",
    table,
    # Without the filter, DuckDB compares every row of the source.
    if ("cnpj_basico" %in% keep) {
      paste(" WHERE cnpj_basico IN", sql_list(roots))
    },
    ")"
  )$n
  duckdb::duckdb_unregister(con, "built_rows")
  if (changed > 0) {
    cli::cli_abort(
      "{changed} row{?s} of {.val {table}} differ from the source."
    )
  }
}
DBI::dbDisconnect(con, shutdown = TRUE)
unlink(file.path(work_dir, "duckdb-tmp"), recursive = TRUE)

# Copy --------------------------------------------------------------------

shipped <- c(
  file.path(month, c("files.csv", "Motivos.zip")),
  file.path("ecf", snapshot, "files.csv"),
  unlist(lapply(
    file.path(c(month, file.path("ecf", snapshot)), "parquet"),
    function(dir) {
      # Without `all.files`, hidden files such as `.lock` stay behind.
      files <- list.files(file.path(stage_dir, dir), recursive = TRUE)
      return(file.path(dir, files))
    }
  ))
)
unlink(output_dir, recursive = TRUE)
targets <- file.path(output_dir, shipped)
for (dir in unique(dirname(targets))) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
}
copied <- file.copy(file.path(stage_dir, shipped), targets)
if (!all(copied)) {
  cli::cli_abort("Could not copy every file to {.path {output_dir}}.")
}
# exFAT drives mark every file as executable.
Sys.chmod(targets, "644")

# Report ------------------------------------------------------------------

print(removed)
print(removed_by_name)
print(as.data.frame(dplyr::count(companies, kind, state)))
print(vapply(built[names(rows)], nrow, integer(1)))
cli::cli_alert_success(
  "Wrote {length(targets)} files and {sum(file.size(targets))} bytes to {.path {output_dir}}."
)
