# Spike #22: convert Simples and ECF to Zstandard Parquet and report size and time.
csv_dir <- commandArgs(trailingOnly = TRUE)[[1]]
con <- DBI::dbConnect(duckdb::duckdb(shared_home = FALSE))
d <- function(x) {
  sprintf(
    "CASE WHEN %1$s = '00000000' THEN NULL ELSE strptime(%1$s, '%%Y%%m%%d')::DATE END AS %1$s",
    x
  )
}
t1 <- system.time(DBI::dbExecute(
  con,
  sprintf(
    "COPY (SELECT cnpj_basico, opcao_simples, %s, %s, opcao_mei, %s, %s FROM read_csv('%s', delim=';', header=false, all_varchar=true,
   names=['cnpj_basico','opcao_simples','data_opcao_simples','data_exclusao_simples','opcao_mei','data_opcao_mei','data_exclusao_mei']))
   TO 'simples.parquet' (FORMAT parquet, COMPRESSION zstd)",
    d("data_opcao_simples"),
    d("data_exclusao_simples"),
    d("data_opcao_mei"),
    d("data_exclusao_mei"),
    file.path(csv_dir, "F.K03200$W.SIMPLES.CSV.D61114")
  )
))
ecf <- list.files(
  csv_dir,
  pattern = "^(Imunes|Lucro).*[.]csv$",
  full.names = TRUE
)
t2 <- system.time(DBI::dbExecute(
  con,
  sprintf(
    "COPY (SELECT ano::INTEGER ano, cnpj, cnpj_da_scp, forma_de_tributacao, quantidade_de_escrituracoes::INTEGER quantidade_de_escrituracoes,
   regexp_extract(filename, '[^/]+$') file FROM read_csv([%s], delim=',', header=true, all_varchar=true, filename=true, union_by_name=true))
   TO 'ecf.parquet' (FORMAT parquet, COMPRESSION zstd)",
    paste0("'", ecf, "'", collapse = ",")
  )
))
cat(sprintf(
  "simples: %.1f s, %.1f MB\necf: %.1f s, %.1f MB\n",
  t1[["elapsed"]],
  file.size("simples.parquet") / 1e6,
  t2[["elapsed"]],
  file.size("ecf.parquet") / 1e6
))
DBI::dbDisconnect(con, shutdown = TRUE)
