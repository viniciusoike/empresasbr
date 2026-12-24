# Phase 0 source spike ----

args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 4L || identical(args, "--help")) {
  cli::cli_abort(
    "Usage: Rscript tools/spike.R [month|latest] [filename] [table] [output_dir]"
  )
}
month <- if (length(args) >= 1L) args[[1L]] else "latest"
filename <- if (length(args) >= 2L) args[[2L]] else "Estabelecimentos1.zip"
table <- if (length(args) >= 3L) args[[3L]] else "estabelecimentos"
output_dir <- if (length(args) >= 4L) args[[4L]] else "spike-output"

if (!identical(month, "latest") && !grepl("^[0-9]{4}-[0-9]{2}$", month)) {
  cli::cli_abort("{.arg month} must be 'latest' or YYYY-MM.")
}
if (!grepl("^[A-Za-z0-9_.-]+[.]zip$", filename)) {
  cli::cli_abort("{.arg filename} must be a ZIP filename without a path.")
}
if (!grepl("^[a-z_]+$", table)) {
  cli::cli_abort("{.arg table} must be a schema table name.")
}

source <- getFromNamespace("cnpj_source_config", "empresasbr")()
source_url <- getFromNamespace("cnpj_source_url", "empresasbr")
share_token <- getFromNamespace("empresasbr_source", "empresasbr")$share_token
if (!table %in% names(source$file_patterns)) {
  cli::cli_abort("{.arg table} is not a CNPJ source table.")
}
if (!grepl(source$file_patterns[[table]], filename)) {
  cli::cli_abort(
    "{.arg filename} does not match the {.val {table}} source files."
  )
}
list_source <- getFromNamespace("cnpj_source_listing", "empresasbr")
check_download <- getFromNamespace("cnpj_check_download", "empresasbr")
check_archive <- getFromNamespace("cnpj_check_archive", "empresasbr")
convert_csv <- getFromNamespace("cnpj_convert_csv", "empresasbr")
get_schema <- getFromNamespace("cnpj_schema", "empresasbr")
invisible(get_schema(table))

months <- list_source()
available <- months$name[
  months$directory & grepl("^[0-9]{4}-[0-9]{2}$", months$name)
]
if (length(available) == 0L) {
  cli::cli_abort("The source listing contains no monthly folders.")
}
if (identical(month, "latest")) {
  month <- max(available)
}
if (!month %in% available) {
  cli::cli_abort("Month {.val {month}} is absent from the source listing.")
}

run_dir <- file.path(output_dir, month)
dir.create(run_dir, recursive = TRUE, showWarnings = FALSE)
zip_path <- file.path(run_dir, filename)
parquet_path <- file.path(run_dir, paste0(table, ".parquet"))
if (file.exists(parquet_path)) {
  cli::cli_abort("The Parquet output already exists: {.path {parquet_path}}.")
}
utils::write.csv(months, file.path(run_dir, "months.csv"), row.names = FALSE)
files <- list_source(paste0(month, "/"))
utils::write.csv(files, file.path(run_dir, "files.csv"), row.names = FALSE)
selected <- files[!files$directory & files$name == filename, , drop = FALSE]
if (nrow(selected) != 1L || !is.finite(selected$size) || selected$size <= 0) {
  cli::cli_abort("The source listing has no valid size for {.val {filename}}.")
}
expected_size <- selected$size
url <- source_url("cnpj", month, filename)
attempts_path <- file.path(run_dir, "download-attempts.csv")
attempts <- data.frame(
  stage = character(),
  offset_before = numeric(),
  offset_after = numeric(),
  success = logical(),
  status_code = integer(),
  error = character(),
  seconds = numeric()
)

download_once <- function(stage, timeout) {
  before <- if (file.exists(zip_path)) file.info(zip_path)$size else 0
  started <- proc.time()[["elapsed"]]
  result <- tryCatch(
    curl::multi_download(
      url,
      zip_path,
      resume = TRUE,
      progress = interactive(),
      multi_timeout = timeout,
      connecttimeout = 30,
      low_speed_time = 120,
      low_speed_limit = 1024,
      userpwd = paste0(share_token, ":"),
      useragent = "empresasbr phase-0 source spike"
    ),
    error = function(err) {
      data.frame(
        success = FALSE,
        status_code = NA_integer_,
        error = conditionMessage(err)
      )
    }
  )
  after <- if (file.exists(zip_path)) file.info(zip_path)$size else 0
  attempts[nrow(attempts) + 1L, ] <<- list(
    stage,
    before,
    after,
    result$success[[1L]],
    result$status_code[[1L]],
    if ("error" %in% names(result)) result$error[[1L]] else "",
    proc.time()[["elapsed"]] - started
  )
  utils::write.csv(attempts, attempts_path, row.names = FALSE)
  return(result)
}

if (file.exists(zip_path) && file.info(zip_path)$size > expected_size) {
  cli::cli_abort(
    "The existing ZIP exceeds the listed source size: {.path {zip_path}}."
  )
}
if (!file.exists(zip_path) || file.info(zip_path)$size < expected_size) {
  invisible(download_once("interrupted_probe", 10))
}
for (i in seq_len(5L)) {
  result <- download_once(paste0("resume_", i), 1800)
  valid <- tryCatch(
    {
      check_download(result, zip_path, expected_size)
      TRUE
    },
    error = function(err) FALSE
  )
  if (valid) {
    break
  }
  if (i == 5L) {
    cli::cli_abort(
      "Download failed after five resume attempts; see {.path {attempts_path}}."
    )
  }
  Sys.sleep(min(2^i, 30))
}
resumed_206 <- any(
  attempts$offset_before > 0 &
    attempts$success %in% TRUE &
    attempts$status_code == 206L,
  na.rm = TRUE
)

check_archive(zip_path)
archive <- utils::unzip(zip_path, list = TRUE)
entries <- archive$Name[!grepl("/$", archive$Name)]
if (
  length(entries) != 1L ||
    grepl("(^/|^[A-Za-z]:|\\\\|(^|/)\\.\\.(/|$))", entries)
) {
  cli::cli_abort("The ZIP must contain exactly one safe CSV entry.")
}
csv_dir <- file.path(run_dir, "extracted")
dir.create(csv_dir, showWarnings = FALSE)
csv_path <- withCallingHandlers(
  utils::unzip(zip_path, files = entries, exdir = csv_dir),
  warning = function(err) {
    cli::cli_abort(
      "Could not extract the CSV from {.path {zip_path}}.",
      parent = err
    )
  }
)
if (length(csv_path) != 1L || !file.exists(csv_path)) {
  cli::cli_abort("Could not extract the CSV from {.path {zip_path}}.")
}

duckdb_path <- file.path(run_dir, "duckdb")
dir.create(duckdb_path, showWarnings = FALSE)
con <- DBI::dbConnect(
  duckdb::duckdb(),
  dbdir = file.path(duckdb_path, "spike.duckdb"),
  config = list(
    memory_limit = "2GB",
    threads = "2",
    temp_directory = file.path(duckdb_path, "tmp")
  )
)
metrics <- tryCatch(
  convert_csv(csv_path, parquet_path, table, con),
  finally = DBI::dbDisconnect(con, shutdown = TRUE)
)
metrics$month <- month
metrics$filename <- filename
metrics$zip_bytes <- file.info(zip_path)$size
metrics$peak_file_footprint_bound_bytes <- with(
  metrics,
  zip_bytes + csv_bytes + utf8_bytes + parquet_bytes
)
metrics$resume_206_observed <- resumed_206
source_zip_bytes <- sum(files$size[
  !files$directory &
    grepl(paste(source$file_patterns, collapse = "|"), files$name)
])
metrics$source_month_zip_bytes <- source_zip_bytes
metrics$estimated_month_parquet_bytes <- source_zip_bytes *
  metrics$parquet_bytes /
  metrics$zip_bytes
metrics$estimate_basis <- "selected file Parquet/ZIP ratio; not measured month"
utils::write.csv(metrics, file.path(run_dir, "metrics.csv"), row.names = FALSE)
cli::cli_inform(
  "Converted {.val {filename}} for {.val {month}}: {metrics$rows} rows; resume HTTP 206 observed: {resumed_206}."
)
