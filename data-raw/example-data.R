# Builds inst/example/, the small month that cnpj_example() returns. Run this
# script from the package root, after devtools::load_all(). It builds the real
# files with cnpj_build(), selects companies, replaces or blanks personal data,
# writes one small ZIP per source file and builds those.
#
# The files ship to CRAN, whose archive is permanent. When a privacy rule cannot
# be checked for a company, the company is left out. The checks at the end stop
# the script before anything is copied to inst/example/.

source(file.path("data-raw", "example-rules.R"))

# Settings ----------------------------------------------------------------

month <- "2026-11"
snapshot <- "2026-12"

data_dir <- "/Volumes/T7 Touch/bases-de-dados/empresasbr"
work_dir <- file.path(data_dir, "example-work-2026-12-31")

# The folder with the source ZIPs of each table, as cnpj_download() leaves them:
# `<dir>/<month>` and `<dir>/ecf/<snapshot>`. The script only reads them. A table
# that is not built there is built on copies in `work_dir`, which needs about
# 20 GB if none is built. Delete `work_dir` when the sample is ready.
lookup_dir <- file.path(data_dir, "cache", month)
sample_dir <- file.path(data_dir, "example-sample-2026-12-31", month)
ecf_source_dir <- file.path(data_dir, "ecf-test-2026-12-24", "ecf", snapshot)
source_dirs <- c(
  empresas = sample_dir,
  estabelecimentos = lookup_dir,
  socios = sample_dir,
  simples = file.path(data_dir, "simples-test-2026-12-24", month),
  regime_tributario = ecf_source_dir,
  imunes_isentas = file.path(data_dir, "ecf-profile-2026-12-24")
)
ecf_tables <- c("regime_tributario", "imunes_isentas")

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

# Companies left out after reading the names in the output, because a name
# looked like the name or the initials of a person.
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
  "10698885",
  "71762801",
  "40225132",
  "12506175",
  "61162137",
  "52665515",
  "11422502",
  "15981277",
  "51104281",
  "42152763",
  "43886751",
  "58864797",
  "15292079",
  "05824068",
  "13405951",
  "48352017",
  "15473141",
  "34126200",
  "42282497",
  "51597035"
)

# Setup -------------------------------------------------------------------

if (!all(dir.exists(c(source_dirs, lookup_dir)))) {
  cli::cli_abort("Mount the drive with the source files.")
}

dir.create(work_dir, showWarnings = FALSE)

# The folder with the ZIPs of a table and its `parquet/`.
prepare_input <- function(table) {
  source_dir <- source_dirs[[table]]
  manifest <- file.path(source_dir, "parquet", "manifest.csv")
  if (file.exists(manifest) && table %in% utils::read.csv(manifest)$table) {
    return(source_dir)
  }
  is_ecf <- table %in% ecf_tables
  period <- if (is_ecf) snapshot else month
  root <- file.path(work_dir, "inputs", table)
  input_dir <- file.path(if (is_ecf) file.path(root, "ecf") else root, period)
  dir.create(input_dir, recursive = TRUE, showWarnings = FALSE)
  zips <- list.files(
    source_dir,
    cnpj_table_config(table)$file_patterns[[table]]
  )
  sizes <- file.size(file.path(source_dir, zips))
  copied <- file.size(file.path(input_dir, zips)) == sizes
  to_copy <- zips[!copied %in% TRUE]
  file.copy(file.path(source_dir, to_copy), input_dir, overwrite = TRUE)
  utils::write.csv(
    data.frame(table = table, file = zips, size = sizes),
    file.path(input_dir, "files.csv"),
    row.names = FALSE
  )
  cnpj_build(period, table, dir = root)
  return(input_dir)
}
input_dirs <- vapply(names(source_dirs), prepare_input, character(1))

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

# The first eight characters of a CNPJ, which can be letters since July 2026.
run_sql(
  "CREATE MACRO cnpj_root(x) AS substr(regexp_replace(x, '[./-]', '', 'g'), 1, 8)"
)
unknown_format <- read_sql(
  "SELECT
    (SELECT count(*) FROM empresas WHERE NOT coalesce(
      regexp_full_match(cnpj_basico, '[0-9A-Z]{8}'), false)) AS empresas,
    (SELECT count(*) FROM (
      SELECT cnpj FROM regime_tributario
      UNION ALL SELECT cnpj FROM imunes_isentas
    ) WHERE NOT coalesce(regexp_full_match(cnpj,
      '[0-9A-Z]{2}[.][0-9A-Z]{3}[.][0-9A-Z]{3}/[0-9A-Z]{4}-[0-9]{2}'
    ), false)) AS ecf"
)
if (sum(unknown_format) > 0) {
  cli::cli_abort(
    "{sum(unknown_format)} CNPJ{?s} {?has/have} an unknown format."
  )
}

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
  SELECT cnpj_root(cnpj) AS cnpj_basico,
    ano, cnpj, cnpj_da_scp AS scp, forma_de_tributacao AS regime,
    NULL AS cod_nat, 'lucro' AS origin
  FROM regime_tributario
  UNION ALL
  SELECT cnpj_root(cnpj),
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
      cnpj_root(cnpj), razao_social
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

# The words of the names without digits, so `JB2` has the word `JB`.
run_sql(
  "CREATE TEMP TABLE letter_words AS
  SELECT DISTINCT cnpj_basico, kind,
    unnest(name_words(regexp_replace(name, '[0-9]', ' ', 'g'))) AS word
  FROM pool_names JOIN pool USING (cnpj_basico)"
)

# A short word can be the initials of an owner, so private companies can only
# have the short words in the list. `SA`, `ME` and `EPP` must come last.
# Longer words without vowels count as short words.
run_sql(
  "CREATE TEMP TABLE short_word AS
  SELECT DISTINCT cnpj_basico FROM (
    SELECT cnpj_basico, unnest(
      CASE WHEN words[-1] IN ",
  sql_list(short_endings),
  " THEN words[:-2] ELSE words END
    ) AS word
    FROM (
      SELECT cnpj_basico,
        name_words(regexp_replace(name, '[0-9]', ' ', 'g')) AS words
      FROM pool_names JOIN pool USING (cnpj_basico)
      WHERE kind NOT IN ('public', 'state_owned')
    )
  )
  WHERE (length(word) <= 3 OR NOT regexp_matches(word, '[AEIOUY]'))
    AND word NOT IN ",
  sql_list(known_short_words)
)

# A word of four or five letters that is in the initials of a partner, with or
# without particles, or that has the first letters of the names of all partners
# in any order. Representatives are compared in the same way. Partners that are
# companies have no initials.
run_sql(
  "CREATE TEMP TABLE people AS
  SELECT cnpj_basico, role, name_words(name) AS words FROM (
    SELECT DISTINCT cnpj_basico, 'partner' AS role, nome_socio AS name
      FROM socios WHERE identificador_de_socio <> '1'
    UNION SELECT cnpj_basico, 'representative', nome_representante FROM socios
  )
  SEMI JOIN pool USING (cnpj_basico)
  WHERE name <> '' AND len(name_words(name)) > 0"
)
run_sql(
  "CREATE MACRO initials(words) AS
  array_to_string(list_transform(words, lambda w: w[1]), '')"
)
run_sql(
  "CREATE TEMP TABLE has_initials AS
  WITH full_initials AS (
    SELECT cnpj_basico, initials(words) AS letters FROM people
    UNION SELECT cnpj_basico, initials(list_filter(words, lambda w: w NOT IN ",
  sql_list(particles),
  ")) FROM people
  ), together AS (
    SELECT cnpj_basico, string_agg(words[1][1], '' ORDER BY words[1][1]) AS word
    FROM people GROUP BY cnpj_basico, role
  )
  SELECT DISTINCT w.cnpj_basico
  FROM letter_words w
  WHERE w.kind <> 'public' AND length(w.word) IN (4, 5) AND w.word NOT IN ",
  sql_list(legal_forms),
  " AND (
    EXISTS (
      SELECT 1 FROM full_initials f
      WHERE f.cnpj_basico = w.cnpj_basico AND contains(f.letters, w.word)
    )
    OR (
      w.cnpj_basico,
      array_to_string(list_sort(string_split(w.word, '')), '')
    ) IN (FROM together)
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
  "CREATE TEMP TABLE common_names AS
  SELECT p.word FROM person_words p LEFT JOIN company_words c USING (word)
  WHERE length(p.word) >= 4 AND p.n >= ",
  min_bearers,
  " AND p.n > ",
  max_person_share,
  " * coalesce(c.n, 0)"
)
run_sql(
  "CREATE TEMP TABLE compound_words AS
  WITH rare AS (
    SELECT DISTINCT w.word FROM pool_words w
    LEFT JOIN company_words c USING (word)
    WHERE coalesce(c.n, 0) < ",
  min_common,
  "
  )
  SELECT DISTINCT rare.word FROM rare JOIN common_names
    ON contains(rare.word, common_names.word)"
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

# Names with five digits or more can hold a CPF, a CNPJ or a phone number. Some
# individual entrepreneurs have a name that starts with the root of the CNPJ.
# Control characters are broken accents.
run_sql(
  "CREATE TEMP TABLE odd_name AS
  SELECT DISTINCT cnpj_basico FROM pool_names
  WHERE length(regexp_replace(name, '[^0-9]', '', 'g')) >= 5
    OR regexp_matches(name, '^[0-9A-Z]{2}[.][0-9A-Z]{3}[.][0-9A-Z]{3}')
    OR regexp_matches(name, '[\\x00-\\x1f\\x7f-\\x9f@]')"
)

removed_by_name <- read_sql(
  "SELECT count(*) AS pool,
    count(*) FILTER (WHERE cnpj_basico IN (FROM shares_word)) AS shared_word,
    count(*) FILTER (WHERE cnpj_basico IN (FROM has_initials)) AS initials,
    count(*) FILTER (WHERE cnpj_basico IN (FROM short_word)) AS short_word,
    count(*) FILTER (WHERE cnpj_basico IN (FROM short_word)
      AND cnpj_basico NOT IN (FROM has_initials)
      AND cnpj_basico NOT IN (FROM shares_word)
      AND cnpj_basico NOT IN (FROM person_like)
      AND cnpj_basico NOT IN (FROM odd_name)) AS only_short_word,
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
    AND cnpj_basico NOT IN (FROM has_initials)
    AND cnpj_basico NOT IN (FROM short_word)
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
  WHERE cnpj_root(cnpj)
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
  WHERE cnpj_root(cnpj)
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
listing <- utils::read.csv(file.path(sample_dir, "files.csv"))
lookup_zips <- listing$file[listing$table %in% cnpj_lookup_tables]
file.copy(file.path(lookup_dir, lookup_zips), month_dir)

# The listing that cnpj_download() writes, with the sizes of the small ZIPs.
listing$size <- file.size(file.path(month_dir, listing$file))
utils::write.csv(listing, file.path(month_dir, "files.csv"), row.names = FALSE)

ecf_listing <- utils::read.csv(
  file.path(ecf_source_dir, "files.csv")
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
  stats::setNames(nm = c(names(rows), "qualificacoes", "paises", "municipios")),
  function(table) dplyr::collect(dplyr::tbl(built_con, table))
)
DBI::dbDisconnect(built_con, shutdown = TRUE)
roots <- built$empresas$cnpj_basico

# The rules of example-rules.R, on the real names of the partners.
real_partners <- read_sql(
  "SELECT cnpj_basico, identificador_de_socio, nome_socio, nome_representante
  FROM socios WHERE cnpj_basico IN ",
  sql_list(roots)
)
partners_of <- split(
  real_partners,
  factor(real_partners$cnpj_basico, levels = roots)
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
    root = cnpj_root(built$imunes_isentas$cnpj),
    name = built$imunes_isentas$razao_social
  )
)
names_of <- split(
  company_names$name,
  factor(company_names$root, levels = roots)
)
is_public <- startsWith(built$empresas$natureza_juridica, "1")
is_private <- !is_public &
  !built$empresas$natureza_juridica %in% c("2011", "2038")
check_rule <- function(broken, rule) {
  return(stop_if_any(roots[vapply(seq_along(roots), broken, logical(1))], rule))
}

check_rule(
  function(i) {
    partner <- partners_of[[i]]
    people <- c(partner$nome_socio, partner$nome_representante)
    return(shares_word(names_of[[i]], people))
  },
  "A company shares a word with a partner."
)
check_rule(
  function(i) {
    partner <- partners_of[[i]]
    people <- partner$nome_socio[partner$identificador_de_socio != "1"]
    return(
      !is_public[[i]] &&
        (has_initials(names_of[[i]], people) ||
          has_initials(names_of[[i]], partner$nome_representante))
    )
  },
  "A company has the initials of a partner."
)
check_rule(
  function(i) is_private[[i]] && has_short_word(names_of[[i]]),
  "A private company has a short word that is not in the list."
)
check_rule(
  function(i) has_odd_text(names_of[[i]]),
  "A name can hold a document or has broken characters."
)

word_counts <- read_sql(
  "SELECT w.word, coalesce(p.n, 0) AS person, coalesce(c.n, 0) AS company
  FROM (SELECT DISTINCT word FROM pool_words) w
  LEFT JOIN person_words p USING (word) LEFT JOIN company_words c USING (word)"
)
common_names <- read_sql("SELECT word FROM common_names")$word
head_offices <- built$estabelecimentos[
  built$estabelecimentos$matriz_filial == "1",
]
places <- built$municipios$descricao[match(
  head_offices$municipio[match(roots, head_offices$cnpj_basico)],
  built$municipios$codigo
)]
check_rule(
  function(i) {
    return(like_person(
      names_of[[i]],
      places = if (is_public[[i]]) places[[i]] else character(),
      counts = word_counts,
      common_names = common_names,
      max_person_share = max_person_share,
      min_common = min_common
    ))
  },
  "A company has a word that looks like the name of a person."
)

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

# These columns must be blank, and the others must keep the values of the source.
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
filled <- vapply(
  edited,
  function(column) any(!built$estabelecimentos[[column]] %in% c("", NA)),
  logical(1)
)
if (any(filled)) {
  cli::cli_abort("These columns must be blank: {.field {edited[filled]}}.")
}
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
