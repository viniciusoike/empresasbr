# Downloads and builds one full month, then writes build evidence without
# registry data. Used by the "Build CNPJ month" workflow.
#
# Usage: Rscript tools/build-month.R [month|latest] [output_dir]

args <- commandArgs(trailingOnly = TRUE)
month <- if (length(args) >= 1L) args[[1L]] else "latest"
output_dir <- if (length(args) >= 2L) args[[2L]] else "build-output"
source_config <- getFromNamespace("cnpj_source_config", "empresasbr")
tables <- names(source_config("cnpj")$file_patterns)

# The source often fails for minutes at a time, and a full month has taken
# several calls. Each call resumes the files that are already complete.
download_calls <- 8L
started <- Sys.time()
for (call in seq_len(download_calls)) {
  result <- tryCatch(
    empresasbr::cnpj_download(month = month, tables = tables, dir = output_dir),
    error = function(err) err
  )
  if (!inherits(result, "error")) {
    break
  }
  if (call == download_calls) {
    stop(result)
  }
  cli::cli_alert_warning(
    "Download call {call} of {download_calls} failed: {conditionMessage(result)}"
  )
  Sys.sleep(300)
}
download_minutes <- as.numeric(difftime(Sys.time(), started, units = "mins"))
month <- result$month[[1L]]

started <- Sys.time()
manifest <- empresasbr::cnpj_build(
  month = month,
  tables = tables,
  dir = output_dir
)
build_minutes <- as.numeric(difftime(Sys.time(), started, units = "mins"))

evidence_dir <- file.path(output_dir, "evidence")
dir.create(evidence_dir, showWarnings = FALSE)
month_dir <- file.path(output_dir, month)
file.copy(file.path(month_dir, "files.csv"), evidence_dir, overwrite = TRUE)
file.copy(
  file.path(month_dir, "parquet", "manifest.csv"),
  evidence_dir,
  overwrite = TRUE
)
summary <- data.frame(
  month = month,
  download_calls = call,
  download_minutes = round(download_minutes, 1),
  build_minutes = round(build_minutes, 1),
  zip_bytes = sum(result$size),
  parquet_bytes = sum(manifest$parquet_bytes),
  rows = sum(manifest$rows),
  duplicate_rows = sum(manifest$duplicate_rows),
  blank_rows = sum(manifest$blank_rows)
)
utils::write.csv(
  summary,
  file.path(evidence_dir, "summary.csv"),
  row.names = FALSE
)
cli::cli_alert_success(
  "Built {month}: {summary$rows} rows in {summary$build_minutes} minutes."
)
