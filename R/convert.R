# DuckDB fails to read a line longer than this many bytes.
cnpj_max_line_bytes <- 2000000

# `input` is a file path or an unopened connection, such as `unz()`. `header` is
# a first line to add to the output, with the line ending of the source.
cnpj_transcode <- function(
  input,
  output,
  chunk_size = 1024L * 1024L,
  encoding = cnpj_source_config()$encoding,
  header = NULL,
  quote = "\""
) {
  src <- if (is.character(input)) file(input) else input
  open(src, "rb")
  on.exit(close(src))
  dest <- file(output, "wb")
  on.exit(close(dest), add = TRUE)
  total <- 0
  nul_bytes <- 0
  # The start of the file, held until the line ending is known.
  start <- raw()
  repeat {
    bytes <- readBin(src, "raw", n = chunk_size)
    at_end <- length(bytes) == 0L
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
    if (!is.null(header)) {
      start <- c(start, bytes)
      # A longer first record cannot be read, so the search stops there.
      final <- at_end || length(start) > cnpj_max_line_bytes
      line_ending <- cnpj_line_ending(start, quote, final)
      if (is.null(line_ending)) {
        next
      }
      writeBin(charToRaw(paste0(header, line_ending)), dest)
      bytes <- start
      header <- NULL
    }
    writeBin(bytes, dest)
    if (at_end) {
      break
    }
  }
  return(invisible(list(bytes = total, nul_bytes = nul_bytes)))
}

# The line ending of a CSV that starts with `bytes`: the first line break
# outside quotes. Returns NULL if more bytes are needed to find it. If `final`
# is TRUE there are no more, and the first line break inside quotes or, without
# any, a line feed is used.
cnpj_line_ending <- function(bytes, quote, final) {
  lf <- charToRaw("\n")
  cr <- charToRaw("\r")
  breaks <- which(bytes == lf | bytes == cr)
  # An escaped quote is two quotes, so an odd count means inside a field.
  quotes <- cumsum(bytes == charToRaw(quote))
  first <- breaks[quotes[breaks] %% 2 == 0][1]
  if (is.na(first) && final) {
    first <- breaks[1]
  }
  if (is.na(first)) {
    return(if (final) "\n")
  }
  if (bytes[first] == lf) {
    return("\n")
  }
  if (first == length(bytes)) {
    # The next byte may be the line feed of a CRLF.
    return(if (final) "\r")
  }
  return(if (bytes[first + 1L] == lf) "\r\n" else "\r")
}

# Cleaning rules that read dates. `missing` holds the source sentinels for a
# missing date. Any other value that does not parse counts as invalid.
cnpj_date_rules <- list(
  invalid_date_to_null = list(
    pattern = "[0-9]{8}",
    format = "%Y%m%d",
    missing = c("", "0", "00000000")
  ),
  date_dmy = list(
    pattern = "[0-9]{2}/[0-9]{2}/[0-9]{4}",
    format = "%d/%m/%Y",
    missing = ""
  )
)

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
  entry <- cnpj_table_config(table)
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
  # DuckDB takes the first line break of a file as its line ending, even inside
  # a quoted field. A header line puts the right line ending first.
  header <- if (!entry$header) paste(schema$column, collapse = entry$delimiter)
  started <- proc.time()[["elapsed"]]
  transcoded <- list(bytes = 0, nul_bytes = 0)
  for (i in seq_along(input)) {
    result <- cnpj_transcode(
      input[[i]],
      utf8[[i]],
      encoding = entry$encoding,
      header = header,
      quote = entry$quote
    )
    transcoded <- Map(`+`, transcoded, result)
  }
  transcoding_seconds <- proc.time()[["elapsed"]] - started
  quote <- function(x) as.character(DBI::dbQuoteString(con, x))
  columns <- paste(paste0(quote(schema$column), ": 'VARCHAR'"), collapse = ", ")
  # By default, a folder named `uf=SP` in the path replaces the column `uf`.
  reader <- paste0(
    "read_csv([",
    paste(quote(cnpj_readable_paths(con, utf8)), collapse = ", "),
    "], header = true, auto_detect = false, delim = ",
    quote(entry$delimiter),
    ", quote = ",
    quote(entry$quote),
    ", escape = ",
    quote(entry$quote),
    ", columns = {",
    columns,
    "}, force_not_null = [",
    paste(quote(schema$column), collapse = ", "),
    "], strict_mode = true, hive_partitioning = false)"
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
  # The date in a text column, or NULL when the value does not follow the rule.
  parse_date <- function(column, cleaning) {
    rule <- cnpj_date_rules[[cleaning]]
    return(sprintf(
      "CASE WHEN regexp_full_match(%s, '%s') THEN CAST(try_strptime(%s, '%s') AS DATE) END",
      column,
      rule$pattern,
      column,
      rule$format
    ))
  }
  select <- vapply(
    seq_len(nrow(schema)),
    function(i) {
      column <- as.character(DBI::dbQuoteIdentifier(con, schema$column[i]))
      value <- switch(
        schema$cleaning[i],
        none = column,
        invalid_date_to_null = ,
        date_dmy = parse_date(column, schema$cleaning[i]),
        # Some CNAE codes lost their leading zero in the source.
        pad_cnae = paste0(
          "regexp_replace(",
          column,
          ", '^([0-9]{6})$', '0\\1')"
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
  # Both counts cover the source rows, before duplicates are dropped.
  count_values <- function(conditions) {
    if (length(conditions) == 0L) {
      return(0)
    }
    counts <- paste0("count(*) FILTER (WHERE ", conditions, ")")
    counts <- paste(counts, collapse = " + ")
    return(
      DBI::dbGetQuery(
        con,
        paste("SELECT", counts, "AS n FROM", source_reader)
      )$n
    )
  }
  dates <- schema[schema$cleaning %in% names(cnpj_date_rules), ]
  invalid_dates <- count_values(vapply(
    seq_len(nrow(dates)),
    function(i) {
      column <- as.character(DBI::dbQuoteIdentifier(con, dates$column[i]))
      missing <- cnpj_date_rules[[dates$cleaning[i]]]$missing
      return(paste0(
        column,
        " NOT IN (",
        paste(quote(missing), collapse = ", "),
        ") AND ",
        parse_date(column, dates$cleaning[i]),
        " IS NULL"
      ))
    },
    character(1)
  ))
  cnaes <- schema$column[schema$cleaning == "pad_cnae"]
  padded_codes <- count_values(sprintf(
    "regexp_full_match(%s, '[0-9]{6}')",
    as.character(DBI::dbQuoteIdentifier(con, cnaes))
  ))
  query <- paste("SELECT", paste(select, collapse = ", "), "FROM", reader)
  dedupe <- cnpj_dedupe(query, table, schema, con, duplicate_rows)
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
    paste0(
      "SELECT count(*) AS n FROM read_parquet(",
      quote(cnpj_readable_paths(con, partial)),
      ", hive_partitioning = false)"
    )
  )$n
  metrics <- data.frame(
    table = table,
    rows = as.numeric(rows),
    invalid_dates = as.numeric(invalid_dates),
    nul_bytes = transcoded$nul_bytes,
    duplicate_rows = dedupe$duplicate_rows,
    blank_rows = dedupe$blank_rows,
    padded_codes = as.numeric(padded_codes),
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

# The paths of temporary files for DuckDB to read. As a pattern, a path with glob
# characters could also match through a symbolic link, and DuckDB would read the
# file twice. If DuckDB cannot escape a path, the paths stay as they are. The
# pattern then usually matches no file, and DuckDB reads it as a name.
cnpj_readable_paths <- function(con, paths) {
  resolved <- normalizePath(paths, winslash = "/", mustWork = TRUE)
  readable <- tryCatch(
    cnpj_escape_paths(con, resolved, shown = paths),
    empresasbr_unreadable_path = function(err) paths
  )
  return(readable)
}

# Drops two objective defects among rows that share a key: exact duplicate
# rows, and blank rows when the key also has a complete row. A row is blank
# when every non-key column is empty, zero or NULL. Conflicting rows are kept.
# Tables without a key compare every column, so only exact duplicates go.
cnpj_dedupe <- function(query, table, schema, con, duplicate_rows) {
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
      "SELECT count(*) AS n FROM (SELECT 1 FROM (",
      query,
      ") GROUP BY ",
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
      if (values$cleaning[i] %in% names(cnpj_date_rules)) {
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
