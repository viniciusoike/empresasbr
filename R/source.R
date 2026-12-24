empresasbr_source <- list(
  root = "https://arquivos.receitafederal.gov.br/public.php/webdav/",
  share_token = "gn672Ad4CF8N6TK",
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
      layout_url = "https://www.gov.br/receitafederal/dados/cnpj-metadados.pdf"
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
  backoff = function(n) min(2^n, 60)
) {
  req <- httr2::request(cnpj_source_url(file = path)) |>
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
      cli::cli_abort(
        "The CNPJ source has no folder {.val {path}} (HTTP 404).",
        class = "empresasbr_source_not_found"
      )
    }
    if (attempt < max_tries) Sys.sleep(backoff(attempt))
  }
  if (is.null(resp) || inherits(resp, "error")) {
    cli::cli_abort(
      "The CNPJ source request failed after {max_tries} attempts.",
      parent = resp
    )
  }
  if (!cnpj_listing_valid(resp)) {
    cli::cli_abort(
      "The CNPJ source did not return a valid WebDAV 207 listing after {max_tries} attempts (HTTP {httr2::resp_status(resp)})."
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
    ))
  )
  return(result[!is.na(props), , drop = FALSE])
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
