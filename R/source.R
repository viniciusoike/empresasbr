empresasbr_source <- list(
  root = "https://arquivos.receitafederal.gov.br/public.php/webdav/",
  share_token = "gn672Ad4CF8N6TK",
  user_agent = "empresasbr (https://github.com/viniciusoike/empresasbr)",
  month_pattern = "^[0-9]{4}-[0-9]{2}$",
  sources = list(
    cnpj = list(
      path = "Dados/Cadastros/CNPJ/",
      monthly = TRUE,
      file_patterns = c(
        empresas = "^Empresas[0-9]+[.]zip$",
        estabelecimentos = "^Estabelecimentos[0-9]+[.]zip$",
        socios = "^Socios[0-9]+[.]zip$",
        cnaes = "^Cnaes[.]zip$",
        motivos = "^Motivos[.]zip$",
        municipios = "^Municipios[.]zip$",
        naturezas = "^Naturezas[.]zip$",
        paises = "^Paises[.]zip$",
        qualificacoes = "^Qualificacoes[.]zip$",
        simples = "^Simples[.]zip$"
      ),
      encoding = "ISO-8859-1",
      delimiter = ";",
      quote = "\"",
      header = FALSE,
      multiple_csvs = FALSE,
      layout_url = "https://www.gov.br/receitafederal/dados/cnpj-metadados.pdf"
    ),
    # The source replaces these files under the same names. A snapshot is the
    # month of the newest file that matches `snapshot_pattern`.
    ecf = list(
      path = "Dados/Obrigacoes_Acessorias/ECF/",
      monthly = FALSE,
      snapshot_pattern = "^entidades-.*[.]zip$",
      file_patterns = c(
        regime_tributario = "^entidades-lucro-(real|presumido|arbitrado)[.]zip$",
        imunes_isentas = "^entidades-imunes-e-isentas[.]zip$"
      ),
      encoding = "UTF-8",
      # The tables of this source have different delimiters.
      delimiter = c(regime_tributario = ",", imunes_isentas = "|"),
      quote = "",
      header = TRUE,
      multiple_csvs = TRUE,
      layout_url = "https://arquivos.receitafederal.gov.br/public.php/webdav/Dados/Obrigacoes_Acessorias/ECF/"
    )
  )
)

cnpj_source_config <- function(source = "cnpj") {
  sources <- empresasbr_source$sources
  if (
    !is.character(source) ||
      length(source) != 1L ||
      is.na(source) ||
      !source %in% names(sources)
  ) {
    cli::cli_abort(
      c(
        "Unknown source {.val {source}}.",
        i = "Choose one of {.or {.val {names(sources)}}}."
      ),
      class = "empresasbr_unknown_source"
    )
  }
  return(sources[[source]])
}

# The source configuration of a table, with the delimiter of that table.
cnpj_table_config <- function(table) {
  entry <- cnpj_source_config(names(cnpj_table_sources(table)))
  if (!is.null(names(entry$delimiter))) {
    entry$delimiter <- entry$delimiter[[table]]
  }
  return(entry)
}

# Splits tables by source, as a named list with one vector of tables per
# source. An explicit month cannot select tables of two sources, because each
# source has its own months.
cnpj_table_sources <- function(
  tables,
  month = "latest",
  call = parent.frame()
) {
  sources <- lapply(empresasbr_source$sources, function(entry) {
    return(intersect(tables, names(entry$file_patterns)))
  })
  sources <- sources[lengths(sources) > 0L]
  if (length(sources) > 1L && !identical(month, "latest")) {
    cli::cli_abort(
      c(
        "An explicit {.arg month} cannot select tables of more than one source.",
        i = "Use {.code month = \"latest\"}, or a separate call for each group below.",
        stats::setNames(
          vapply(sources, \(x) cli::format_inline("{.val {x}}"), character(1)),
          rep("*", length(sources))
        )
      ),
      call = call
    )
  }
  return(sources)
}

# The folder or URL that holds the months of a source. Snapshots of sources
# that are not monthly go in a subfolder.
cnpj_source_root <- function(source, root) {
  if (cnpj_source_config(source)$monthly) {
    return(root)
  }
  return(paste0(root, "/", source))
}

cnpj_source_url <- function(source = "cnpj", month = NULL, file = "") {
  entry <- cnpj_source_config(source)
  folder <- paste0(empresasbr_source$root, entry$path)
  if (!is.null(month)) {
    if (!entry$monthly) {
      cli::cli_abort(
        "Source {.val {source}} is not published by month.",
        class = "empresasbr_invalid_month"
      )
    }
    folder <- paste0(folder, month, "/")
  }
  return(paste0(folder, file))
}

cnpj_listing_valid <- function(resp) {
  if (httr2::resp_status(resp) != 207L || length(resp$body) == 0L) {
    return(FALSE)
  }
  doc <- tryCatch(
    xml2::read_xml(httr2::resp_body_raw(resp)),
    error = function(e) NULL
  )
  return(
    !is.null(doc) &&
      length(xml2::xml_find_all(
        doc,
        "/d:multistatus/d:response/d:propstat[d:status='HTTP/1.1 200 OK']/d:prop",
        c(d = "DAV:")
      )) >
        0L
  )
}

cnpj_source_listing <- function(
  path = "",
  max_tries = 10L,
  backoff = function(n) min(2^n, 60),
  source = "cnpj"
) {
  entry <- cnpj_source_config(source)
  req <- httr2::request(cnpj_source_url(source, file = path)) |>
    httr2::req_auth_basic(empresasbr_source$share_token, "") |>
    httr2::req_method("PROPFIND") |>
    httr2::req_headers(Depth = "1", `Cache-Control` = "no-cache") |>
    httr2::req_user_agent("Mozilla/5.0 empresasbr source spike") |>
    httr2::req_body_raw(
      '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:allprop/></d:propfind>',
      type = "application/xml; charset=UTF-8"
    ) |>
    httr2::req_timeout(30) |>
    httr2::req_error(is_error = function(resp) FALSE)
  resp <- NULL
  for (attempt in seq_len(max_tries)) {
    # A new query on each attempt avoids reusing an empty cached response.
    nonce <- format(as.numeric(Sys.time()), scientific = FALSE, digits = 16)
    resp <- tryCatch(
      httr2::req_perform(httr2::req_url_query(req, empresasbr_probe = nonce)),
      error = identity
    )
    if (
      !inherits(resp, "error") && !is.null(resp) && cnpj_listing_valid(resp)
    ) {
      break
    }
    if (!inherits(resp, "error") && httr2::resp_status(resp) == 404L) {
      folder <- if (entry$monthly) path else entry$path
      cli::cli_abort(
        "The CNPJ source has no folder {.val {folder}} (HTTP 404).",
        class = "empresasbr_source_not_found"
      )
    }
    if (attempt < max_tries) Sys.sleep(backoff(attempt))
  }
  if (is.null(resp) || inherits(resp, "error")) {
    cli::cli_abort(
      "The CNPJ source request failed after {max_tries} attempt{?s}.",
      parent = resp
    )
  }
  if (!cnpj_listing_valid(resp)) {
    cli::cli_abort(
      "The CNPJ source did not return a valid WebDAV 207 listing after {max_tries} attempt{?s} (HTTP {httr2::resp_status(resp)})."
    )
  }
  doc <- xml2::read_xml(httr2::resp_body_raw(resp))
  nodes <- xml2::xml_find_all(doc, "/d:multistatus/d:response", c(d = "DAV:"))
  props <- xml2::xml_find_first(
    nodes,
    "d:propstat[d:status='HTTP/1.1 200 OK']/d:prop",
    c(d = "DAV:")
  )
  href <- xml2::xml_text(xml2::xml_find_first(nodes, "d:href", c(d = "DAV:")))
  modified <- xml2::xml_text(xml2::xml_find_first(
    props,
    "d:getlastmodified",
    c(d = "DAV:")
  ))
  result <- data.frame(
    name = basename(sub("/$", "", utils::URLdecode(href))),
    size = as.numeric(xml2::xml_text(xml2::xml_find_first(
      props,
      "d:getcontentlength",
      c(d = "DAV:")
    ))),
    directory = !is.na(xml2::xml_find_first(
      props,
      "d:resourcetype/d:collection",
      c(d = "DAV:")
    )),
    # curl reads the English month names in any locale.
    modified = format(
      curl::parse_date(modified),
      "%Y-%m-%dT%H:%M:%SZ",
      tz = "UTC"
    )
  )
  return(result[!is.na(props), , drop = FALSE])
}

# Compares the last bytes of a complete local file with the source. Returns NA
# when the source gives no usable answer.
cnpj_matches_source <- function(path, url, size) {
  n <- min(size, 4096)
  range <- sprintf("%.0f-%.0f", size - n, size - 1)
  # The answer goes to disk, because some versions of libcurl do not apply
  # `maxfilesize` to answers of unknown size.
  body <- tempfile()
  on.exit(unlink(body))
  req <- httr2::request(url) |>
    httr2::req_auth_basic(empresasbr_source$share_token, "") |>
    httr2::req_user_agent(empresasbr_source$user_agent) |>
    httr2::req_headers(Range = paste0("bytes=", range)) |>
    httr2::req_timeout(30) |>
    # Without this limit, a server that ignores `Range` sends the whole file.
    httr2::req_options(maxfilesize = n)
  remote <- tryCatch(
    {
      resp <- httr2::req_perform(req, path = body)
      # Other bytes, or bytes of a file of another size, prove nothing.
      sent <- httr2::resp_header(resp, "Content-Range")
      expected <- sprintf("bytes %s/%.0f", range, size)
      if (httr2::resp_status(resp) == 206L && identical(sent, expected)) {
        httr2::resp_body_raw(resp)
      }
    },
    error = function(err) NULL
  )
  local <- cnpj_read_bytes(path, size - n, n)
  if (length(remote) != n || is.null(local)) {
    return(NA)
  }
  return(identical(remote, local))
}

cnpj_check_download <- function(result, path, expected_size) {
  if (
    nrow(result) != 1L ||
      !isTRUE(result$success) ||
      !result$status_code %in% c(200L, 206L, 416L)
  ) {
    cli::cli_abort("The CNPJ download failed; keep the partial file and retry.")
  }
  if (
    !file.exists(path) ||
      !is.finite(expected_size) ||
      file.info(path)$size != expected_size
  ) {
    cli::cli_abort(
      "The downloaded file does not match the WebDAV size ({expected_size} bytes)."
    )
  }
  return(invisible(path))
}
