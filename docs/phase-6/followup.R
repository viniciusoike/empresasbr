# Spike #22: follow-up checks on anomalies found by profile.R.
csv_dir <- commandArgs(trailingOnly = TRUE)[[1]]
con <- DBI::dbConnect(duckdb::duckdb(shared_home = FALSE))
q <- function(sql) {
  cat("\n--", gsub("\\s+", " ", sql), "\n")
  print(as.data.frame(DBI::dbGetQuery(con, sql)), row.names = FALSE)
}
DBI::dbExecute(
  con,
  sprintf(
    "CREATE TABLE s AS SELECT * FROM read_csv('%s', delim=';', header=false, all_varchar=true,
  names=['cnpj_basico','opcao_simples','data_opcao_simples','data_exclusao_simples','opcao_mei','data_opcao_mei','data_exclusao_mei'])",
    file.path(csv_dir, "F.K03200$W.SIMPLES.CSV.D61114")
  )
)
q(
  "SELECT count(*) FILTER (WHERE data_opcao_simples > '20261114') opt_s_future, count(*) FILTER (WHERE data_exclusao_simples > '20261114') exc_s_future,
   count(*) FILTER (WHERE data_opcao_mei > '20261114') opt_m_future, count(*) FILTER (WHERE data_exclusao_mei > '20261114') exc_m_future FROM s"
)
q(
  "SELECT opcao_simples, data_exclusao_simples > '20261114' future, count(*) n FROM s WHERE data_exclusao_simples <> '00000000' GROUP BY ALL ORDER BY ALL"
)
q(
  "SELECT opcao_mei, data_exclusao_mei > '20261114' future, count(*) n FROM s WHERE data_exclusao_mei <> '00000000' GROUP BY ALL ORDER BY ALL"
)
q(
  "SELECT * FROM s WHERE data_exclusao_simples <> '00000000' AND data_exclusao_simples < data_opcao_simples"
)
q(
  "SELECT count(*) n FROM s WHERE data_exclusao_mei <> '00000000' AND data_exclusao_mei < data_opcao_mei"
)
q(
  "SELECT opcao_simples, (data_opcao_simples = '00000000') no_date, count(*) n FROM s GROUP BY ALL ORDER BY ALL"
)
q(
  "SELECT opcao_mei, (data_opcao_mei = '00000000') no_date, count(*) n FROM s GROUP BY ALL ORDER BY ALL"
)
q("SELECT * FROM s WHERE data_opcao_simples = '00000000'")
ecf <- list.files(
  csv_dir,
  pattern = "^(Imunes|Lucro).*[.]csv$",
  full.names = TRUE
)
DBI::dbExecute(
  con,
  sprintf(
    "CREATE TABLE e AS SELECT * EXCLUDE filename, regexp_extract(filename, '[^/]+$') file FROM read_csv([%s], delim=',', header=true, all_varchar=true, filename=true, union_by_name=true)",
    paste0("'", ecf, "'", collapse = ",")
  )
)
q("SELECT length(cnpj_da_scp) len, count(*) n FROM e GROUP BY 1 ORDER BY 1")
q(
  "SELECT a.* FROM e a JOIN (SELECT file, ano, cnpj, cnpj_da_scp FROM e GROUP BY ALL HAVING count(*) > 1) d USING (file, ano, cnpj, cnpj_da_scp) ORDER BY cnpj, ano, forma_de_tributacao LIMIT 16"
)
q(
  "SELECT count(*) n_exact_dup_within_file FROM (SELECT file, ano, cnpj, cnpj_da_scp, forma_de_tributacao, quantidade_de_escrituracoes FROM e GROUP BY ALL HAVING count(*) > 1)"
)
q(
  "SELECT count(*) n_cross_file_same_forma FROM (SELECT ano, cnpj, cnpj_da_scp, forma_de_tributacao FROM e GROUP BY ALL HAVING count(DISTINCT file) > 1)"
)
q(
  "SELECT count(*) n_cross_file_diff_forma FROM (SELECT ano, cnpj, cnpj_da_scp FROM e GROUP BY ALL HAVING count(DISTINCT forma_de_tributacao) > 1)"
)
q(
  "SELECT string_agg(DISTINCT forma_de_tributacao, ' + ' ORDER BY forma_de_tributacao) combo, count(*) n FROM (SELECT ano, cnpj, cnpj_da_scp, forma_de_tributacao FROM e GROUP BY ALL) GROUP BY ano, cnpj, cnpj_da_scp HAVING count(*) > 1 ORDER BY n DESC LIMIT 10"
)
q(
  "SELECT count(*) FROM (SELECT ano, cnpj, cnpj_da_scp, string_agg(DISTINCT forma_de_tributacao, ' + ') c FROM e GROUP BY ALL HAVING count(DISTINCT forma_de_tributacao) > 1)"
)
q(
  "SELECT file, count(*) n_filial FROM e WHERE substr(cnpj, 12, 4) <> '0001' GROUP BY 1 ORDER BY 1"
)
q(
  "SELECT count(*) n_basico_multi_cnpj_same_year FROM (SELECT ano, substr(cnpj,1,10) b FROM e WHERE cnpj_da_scp = '0' GROUP BY ALL HAVING count(DISTINCT cnpj) > 1)"
)
DBI::dbDisconnect(con, shutdown = TRUE)
