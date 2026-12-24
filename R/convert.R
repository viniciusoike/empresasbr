# `input` is a file path or an unopened connection, such as `unz()`.
cnpj_transcode <- function(
  input,
  output,
  chunk_size = 1024L * 1024L,
  encoding = cnpj_source_config()$encoding
) {
  src <- if (is.character(input)) file(input) else input
  open(src, "rb")
  on.exit(close(src))
  dest <- file(output, "wb")
  on.exit(close(dest), add = TRUE)
  total <- 0
  nul_bytes <- 0
  repeat {
    bytes <- readBin(src, "raw", n = chunk_size)
    if (length(bytes) == 0L) {
      break
    }
    total <- total + length(bytes)
    # NUL bytes pad some text fields. R strings cannot hold them, so they are
    # dropped and counted.
    nul <- bytes == as.raw(0L)
    if (any(nul)) {
      nul_bytes <- nul_bytes + sum(nul)
      bytes <- bytes[!nul]
    }
    if (encoding != "UTF-8") {
      # Latin-1 is single-byte, so chunk boundaries cannot split a character.
      text <- iconv(rawToChar(bytes), from = encoding, to = "UTF-8")
      bytes <- charToRaw(text)
    }
    writeBin(bytes, dest)
  }
  return(invisible(list(bytes = total, nul_bytes = nul_bytes)))
}

# `input` is one input of cnpj_transcode(), or a list of them for a table
# split into several CSVs.
cnpj_convert_csv <- function(
  input,
  output,
  table,
  con,
  tmpdir = dirname(output)
) {
  schema <- cnpj_schema(table)
  entry <- cnpj_source_config(names(cnpj_table_sources(table)))
  if (file.exists(output)) {
    cli::cli_abort("The output file already exists: {.path {output}}.")
  }
  if (!is.list(input)) {
    input <- list(input)
  }
  # Keep tmpdir on the same file system as output so the final rename works.
  utf8 <- tempfile(rep("csv", length(input)), tmpdir, fileext = ".csv")
  partial <- tempfile(tmpdir = tmpdir, fileext = ".parquet")
  on.exit(unlink(c(utf8, partial)))
  started <- proc.time()[["elapsed"]]
  transcoded <- list(bytes = 0, nul_bytes = 0)
  for (i in seq_along(input)) {
    result <- cnpj_transcode(input[[i]], utf8[[i]], encoding = entry$encoding)
    transcoded <- Map(`+`, transcoded, result)
  }
  transcoding_seconds <- proc.time()[["elapsed"]] - started
  quote <- function(x) as.character(DBI::dbQuoteString(con, x))
  columns <- paste(paste0(quote(schema$column), ": 'VARCHAR'"), collapse = ", ")
  reader <- paste0(
    "read_csv([",
    paste(quote(utf8), collapse = ", "),
    "], header = ",
    tolower(entry$header),
    ", auto_detect = false, delim = ",
    quote(entry$delimiter),
    ", quote = ",
    quote(entry$quote),
    ", escape = ",
    quote(entry$quote),
    ", columns = {",
    columns,
    "}, force_not_null = [",
    paste(quote(schema$column), collapse = ", "),
    "], strict_mode = true)"
  )
  source_reader <- reader
  duplicate_rows <- DBI::dbGetQuery(
    con,
    paste0(
      "SELECT count(*) - (SELECT count(*) FROM (SELECT DISTINCT * FROM ",
      source_reader,
      ")) AS n FROM ",
      source_reader
    )
  )$n
  reader <- paste0("(SELECT DISTINCT * FROM ", reader, ")")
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
        ),
        integer = paste0("CAST(NULLIF(", column, ", '') AS INTEGER)")
      )
      return(paste(value, "AS", column))
    },
    character(1)
  )
  dates <- schema$column[schema$cleaning == "invalid_date_to_null"]
  invalid_dates <- 0
  if (length(dates) > 0L) {
    # Empty strings, 0 and 00000000 are source sentinels for a missing date.
    # Any other value that does not parse as YYYYMMDD counts as invalid.
    dates <- as.character(DBI::dbQuoteIdentifier(con, dates))
    invalid <- paste0(
      "count(*) FILTER (WHERE NOT (",
      dates,
      " IN ('', '0', '00000000') OR (regexp_full_match(",
      dates,
      ", '[0-9]{8}') AND try_strptime(",
      dates,
      ", '%Y%m%d') IS NOT NULL)))"
    )
    invalid_dates <- DBI::dbGetQuery(
      con,
      paste(
        "SELECT",
        paste(invalid, collapse = " + "),
        "AS n FROM",
        source_reader
      )
    )$n
  }
  query <- paste("SELECT", paste(select, collapse = ", "), "FROM", reader)
  dedupe <- cnpj_dedupe(query, reader, table, schema, con, duplicate_rows)
  query <- dedupe$query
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
    invalid_dates = as.numeric(invalid_dates),
    nul_bytes = transcoded$nul_bytes,
    duplicate_rows = dedupe$duplicate_rows,
    blank_rows = dedupe$blank_rows,
    csv_bytes = transcoded$bytes,
    utf8_bytes = sum(file.info(utf8)$size),
    parquet_bytes = file.info(partial)$size,
    transcoding_seconds = transcoding_seconds,
    conversion_seconds = elapsed
  )
  if (!file.rename(partial, output)) {
    cli::cli_abort("Could not publish the Parquet file: {.path {output}}.")
  }
  return(metrics)
}

# Drops two objective defects among rows that share a key: exact duplicate
# rows, and blank rows when the key also has a complete row. A row is blank
# when every non-key column is empty, zero or NULL. Conflicting rows are kept.
# Tables without a key compare every column, so only exact duplicates go.
cnpj_dedupe <- function(query, reader, table, schema, con, duplicate_rows) {
  keys <- cnpj_keys[[table]]
  if (length(keys) == 0L) {
    keys <- schema$column
  }
  none <- list(
    query = query,
    duplicate_rows = as.numeric(duplicate_rows),
    blank_rows = 0
  )
  quoted <- as.character(DBI::dbQuoteIdentifier(con, keys))
  # Cleaned columns can be NULL, and NULL keys must match each other.
  matches <- paste0(
    "(",
    paste0(
      "src.",
      quoted,
      " IS NOT DISTINCT FROM dup.",
      quoted,
      collapse = " AND "
    ),
    ")"
  )
  key_list <- paste(DBI::dbQuoteIdentifier(con, keys), collapse = ", ")
  duplicated_keys <- DBI::dbGetQuery(
    con,
    paste0(
      "SELECT count(*) AS n FROM (SELECT 1 FROM ",
      reader,
      " GROUP BY ",
      key_list,
      " HAVING count(*) > 1)"
    )
  )$n
  if (duplicated_keys == 0) {
    return(none)
  }

  values <- schema[!schema$column %in% keys, , drop = FALSE]
  blank <- vapply(
    seq_len(nrow(values)),
    function(i) {
      column <- as.character(DBI::dbQuoteIdentifier(con, values$column[i]))
      if (values$cleaning[i] == "invalid_date_to_null") {
        return(paste(column, "IS NULL"))
      }
      if (values$cleaning[i] %in% c("decimal_comma", "integer")) {
        return(paste0("coalesce(", column, " = 0, true)"))
      }
      return(paste0("coalesce(regexp_full_match(", column, ", '0*'), true)"))
    },
    character(1)
  )
  blank <- if (length(blank) == 0L) {
    "false"
  } else {
    paste0("(", paste(blank, collapse = " AND "), ")")
  }
  ctes <- paste0(
    "WITH src AS (",
    query,
    "), ",
    "dup AS (SELECT ",
    key_list,
    " FROM src GROUP BY ",
    key_list,
    " HAVING count(*) > 1), ",
    "grp AS (SELECT * FROM src SEMI JOIN dup ON ",
    matches,
    "), ",
    "flagged AS (SELECT *, ",
    blank,
    " AS blank_row, bool_and(",
    blank,
    ") OVER (PARTITION BY ",
    key_list,
    ") AS all_blank FROM grp) "
  )
  counts <- DBI::dbGetQuery(
    con,
    paste0(
      ctes,
      "SELECT (SELECT count(*) FROM flagged ",
      "WHERE blank_row AND NOT all_blank) AS blank_rows"
    )
  )
  query <- paste0(
    ctes,
    "SELECT * FROM src ANTI JOIN dup ON ",
    matches,
    " UNION ALL SELECT * EXCLUDE (blank_row, all_blank) FROM flagged ",
    "WHERE NOT blank_row OR all_blank"
  )
  return(list(
    query = query,
    duplicate_rows = as.numeric(duplicate_rows),
    blank_rows = as.numeric(counts$blank_rows)
  ))
}
