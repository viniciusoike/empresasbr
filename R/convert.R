cnpj_transcode <- function(input, output, chunk_size = 1024L * 1024L) {
  src <- file(input, "rb")
  on.exit(close(src))
  dest <- file(output, "wb")
  on.exit(close(dest), add = TRUE)
  repeat {
    bytes <- readBin(src, "raw", n = chunk_size)
    if (length(bytes) == 0L) {
      break
    }
    # Latin-1 is single-byte, so chunk boundaries cannot split a character.
    text <- iconv(rawToChar(bytes), from = cnpj_source$encoding, to = "UTF-8")
    writeBin(charToRaw(text), dest)
  }
  return(invisible(output))
}

cnpj_convert_csv <- function(input, output, table, con) {
  schema <- cnpj_schema(table)
  if (file.exists(output)) {
    cli::cli_abort("The output file already exists: {.path {output}}.")
  }
  utf8 <- tempfile(tmpdir = dirname(output), fileext = ".csv")
  partial <- tempfile(tmpdir = dirname(output), fileext = ".parquet")
  on.exit(unlink(c(utf8, partial)))
  started <- proc.time()[["elapsed"]]
  cnpj_transcode(input, utf8)
  transcoding_seconds <- proc.time()[["elapsed"]] - started
  quote <- function(x) as.character(DBI::dbQuoteString(con, x))
  columns <- paste(paste0(quote(schema$column), ": 'VARCHAR'"), collapse = ", ")
  reader <- paste0(
    "read_csv(",
    quote(utf8),
    ", header = false, auto_detect = false, ",
    "delim = ",
    quote(cnpj_source$delimiter),
    ", quote = '\"', escape = '\"', ",
    "columns = {",
    columns,
    "}, force_not_null = [",
    paste(quote(schema$column), collapse = ", "),
    "], strict_mode = true)"
  )
  select <- vapply(
    seq_len(nrow(schema)),
    function(i) {
      column <- as.character(DBI::dbQuoteIdentifier(con, schema$column[i]))
      value <- switch(
        schema$cleaning[i],
        none = column,
        invalid_date_to_null = paste0(
          "CASE WHEN regexp_full_match(",
          column,
          ", '[0-9]{8}') THEN CAST(try_strptime(",
          column,
          ", '%Y%m%d') AS DATE) END"
        ),
        decimal_comma = paste0(
          "CAST(replace(NULLIF(",
          column,
          ", ''), ',', '.') AS ",
          schema$type[i],
          ")"
        )
      )
      return(paste(value, "AS", column))
    },
    character(1)
  )
  query <- paste("SELECT", paste(select, collapse = ", "), "FROM", reader)
  DBI::dbExecute(
    con,
    paste0(
      "COPY (",
      query,
      ") TO ",
      quote(partial),
      " (FORMAT PARQUET, COMPRESSION ZSTD)"
    )
  )
  elapsed <- proc.time()[["elapsed"]] - started
  rows <- DBI::dbGetQuery(
    con,
    paste0("SELECT count(*) AS n FROM read_parquet(", quote(partial), ")")
  )$n
  metrics <- data.frame(
    table = table,
    rows = as.numeric(rows),
    csv_bytes = file.info(input)$size,
    utf8_bytes = file.info(utf8)$size,
    parquet_bytes = file.info(partial)$size,
    transcoding_seconds = transcoding_seconds,
    conversion_seconds = elapsed
  )
  if (!file.rename(partial, output)) {
    cli::cli_abort("Could not publish the Parquet file: {.path {output}}.")
  }
  return(metrics)
}
