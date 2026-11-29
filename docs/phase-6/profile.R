# Spike #22: profile Simples and ECF files with DuckDB.
# Usage: Rscript profile.R <csv_dir>
args <- commandArgs(trailingOnly = TRUE)
csv_dir <- args[[1]]
con <- DBI::dbConnect(duckdb::duckdb(shared_home = FALSE))
q <- function(sql) {
  cat("\n--", gsub("\\s+", " ", sql), "\n")
  print(as.data.frame(DBI::dbGetQuery(con, sql)), row.names = FALSE)
}
simples <- file.path(csv_dir, "F.K03200$W.SIMPLES.CSV.D61114")

# Simples ----
DBI::dbExecute(
  con,
  sprintf(
    "CREATE TABLE s AS SELECT * FROM read_csv('%s', delim=';', quote='\"',
   header=false, all_varchar=true, strict_mode=true,
   names=['cnpj_basico','opcao_simples','data_opcao_simples',
          'data_exclusao_simples','opcao_mei','data_opcao_mei',
          'data_exclusao_mei'])",
    simples
  )
)
q("SELECT count(*) n, count(DISTINCT cnpj_basico) n_key FROM s")
q(
  "SELECT count(*) n_exact_dup FROM (SELECT * FROM s GROUP BY ALL HAVING count(*) > 1)"
)
q(
  "SELECT count(*) bad_key FROM s WHERE NOT regexp_full_match(cnpj_basico, '[0-9]{8}')"
)
q(
  "SELECT count(*) alnum_key FROM s WHERE regexp_full_match(cnpj_basico, '[0-9A-Z]{8}') AND NOT regexp_full_match(cnpj_basico, '[0-9]{8}')"
)
q(
  "SELECT opcao_simples, opcao_mei, count(*) n FROM s GROUP BY ALL ORDER BY ALL"
)
for (col in c(
  "data_opcao_simples",
  "data_exclusao_simples",
  "data_opcao_mei",
  "data_exclusao_mei"
)) {
  q(sprintf(
    "SELECT '%1$s' col,
       count(*) FILTER (WHERE %1$s IS NULL) n_null,
       count(*) FILTER (WHERE %1$s = '00000000') n_zero,
       count(*) FILTER (WHERE %1$s <> '00000000' AND try_strptime(%1$s, '%%Y%%m%%d') IS NULL) n_invalid,
       min(%1$s) FILTER (WHERE %1$s <> '00000000') min_val,
       max(%1$s) FILTER (WHERE %1$s <> '00000000') max_val
     FROM s",
    col
  ))
  q(sprintf(
    "SELECT %1$s, count(*) n FROM s WHERE %1$s <> '00000000'
     AND try_strptime(%1$s, '%%Y%%m%%d') IS NULL GROUP BY 1 ORDER BY 2 DESC LIMIT 5",
    col
  ))
}
q(
  "SELECT count(*) n_excl_before_opt FROM s WHERE data_exclusao_simples <> '00000000'
   AND data_exclusao_simples < data_opcao_simples"
)
q(
  "SELECT count(*) mei_not_simples FROM s WHERE opcao_mei = 'S' AND opcao_simples <> 'S'"
)
q(
  "SELECT count(*) s_with_excl FROM s WHERE opcao_simples = 'S' AND data_exclusao_simples <> '00000000'"
)
q(
  "SELECT count(*) n_without_opt_date FROM s WHERE opcao_simples = 'S' AND data_opcao_simples = '00000000'"
)

# ECF ----
ecf <- list.files(
  csv_dir,
  pattern = "^(Imunes|Lucro).*[.]csv$",
  full.names = TRUE
)
DBI::dbExecute(
  con,
  sprintf(
    "CREATE TABLE e AS SELECT *, filename AS file FROM read_csv([%s], delim=',',
   header=true, all_varchar=true, strict_mode=true, filename=true,
   union_by_name=true)",
    paste0("'", ecf, "'", collapse = ",")
  )
)
DBI::dbExecute(con, "UPDATE e SET file = regexp_extract(file, '[^/]+$')")
q("DESCRIBE e")
q(
  "SELECT file, count(*) n, min(ano) min_ano, max(ano) max_ano FROM e GROUP BY 1 ORDER BY 1"
)
q("SELECT file, ano, count(*) n FROM e GROUP BY ALL ORDER BY ALL")
q(
  "SELECT file, forma_de_tributacao, count(*) n FROM e GROUP BY ALL ORDER BY ALL"
)
q(
  "SELECT count(*) bad_cnpj FROM e WHERE NOT regexp_full_match(cnpj, '[0-9]{2}[.][0-9]{3}[.][0-9]{3}/[0-9]{4}-[0-9]{2}')"
)
q(
  "SELECT cnpj, count(*) n FROM e WHERE NOT regexp_full_match(cnpj, '[0-9]{2}[.][0-9]{3}[.][0-9]{3}/[0-9]{4}-[0-9]{2}') GROUP BY 1 ORDER BY 2 DESC LIMIT 5"
)
q("SELECT substr(cnpj, 12, 4) = '0001' is_matriz, count(*) n FROM e GROUP BY 1")
q("SELECT cnpj_da_scp = '0' no_scp, count(*) n FROM e GROUP BY 1")
q(
  "SELECT cnpj_da_scp, count(*) n FROM e WHERE cnpj_da_scp <> '0' GROUP BY 1 ORDER BY 2 DESC LIMIT 5"
)
q(
  "SELECT quantidade_de_escrituracoes q, count(*) n FROM e GROUP BY 1 ORDER BY 1"
)
q(
  "SELECT count(*) n_exact_dup FROM (SELECT ano, cnpj, cnpj_da_scp, forma_de_tributacao, quantidade_de_escrituracoes FROM e GROUP BY ALL HAVING count(*) > 1)"
)
q(
  "SELECT file, count(*) n_dup_key_in_file FROM (SELECT file, ano, cnpj, cnpj_da_scp FROM e GROUP BY ALL HAVING count(*) > 1) GROUP BY 1"
)
q(
  "SELECT count(*) n_dup_ano_cnpj_scp_across_files FROM (SELECT ano, cnpj, cnpj_da_scp FROM e GROUP BY ALL HAVING count(DISTINCT file) > 1)"
)
q(
  "SELECT count(*) n_rows, count(DISTINCT (ano, cnpj, cnpj_da_scp)) n_ano_cnpj_scp,
   count(DISTINCT (ano, cnpj)) n_ano_cnpj,
   count(DISTINCT (ano, cnpj, forma_de_tributacao)) n_ano_cnpj_forma FROM e"
)
q(
  "SELECT count(*) n_ano_cnpj_scp_dup_same_forma FROM (SELECT ano, cnpj, cnpj_da_scp, forma_de_tributacao FROM e GROUP BY ALL HAVING count(*) > 1)"
)
q(
  "SELECT * FROM e WHERE (ano, cnpj, cnpj_da_scp) IN (SELECT (ano, cnpj, cnpj_da_scp) FROM e GROUP BY ALL HAVING count(*) > 1) ORDER BY cnpj, ano LIMIT 12"
)
# Join with Simples on cnpj_basico
q(
  "SELECT count(DISTINCT substr(replace(replace(replace(cnpj,'.',''),'/',''),'-',''),1,8)) n_basico,
   count(DISTINCT substr(replace(replace(replace(cnpj,'.',''),'/',''),'-',''),1,8)) FILTER (WHERE s.cnpj_basico IS NOT NULL) n_in_simples
   FROM e LEFT JOIN s ON s.cnpj_basico = substr(replace(replace(replace(cnpj,'.',''),'/',''),'-',''),1,8)"
)
DBI::dbDisconnect(con, shutdown = TRUE)
