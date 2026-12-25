# A local stand-in for the file server of the Receita Federal. Tests put files
# in it with a modified time; it answers the WebDAV listing requests of httr2
# and the downloads of curl::multi_download() from those files. Nothing
# reaches the network, and a request for an unknown path returns HTTP 404.
#
# `server$listings` holds the folders listed, `server$downloads` one row per
# file requested, with the byte where the transfer started, and
# `server$options` the other arguments of the last curl::multi_download() call.
# `server$ranges` has one row per GET request of httr2, with the first and last
# bytes requested, or `NA` when the request has no range. As in curl, a complete
# file gets the modified time of the source, unless the `filetime` option is
# FALSE.
#
# These settings make the server fail:
# - `server$cut`: transfers stop at a named number of bytes per file.
# - `server$no_resume`: files for which downloads ignore the `Range` header.
# - `server$pages`: a list of HTML pages. Each download request gets the next
#   page, with HTTP status 200, until none is left.
# - `server$listing_failures`: how many of the first listing requests of each
#   folder get HTTP status 500.
# - `server$range_answer`: the answer to a GET request, which is "partial" (the
#   bytes requested), "error" (HTTP 500), "whole" (HTTP 200 with the whole
#   file), "page" (HTTP 200 with an HTML page), "disconnect" (no response),
#   "other bytes" (another part of the file) or "other size" (the header gives
#   the size of another version).
local_source_server <- function(env = parent.frame()) {
  server <- new.env()
  server$root <- withr::local_tempdir(.local_envir = env)
  server$listings <- character()
  server$downloads <- data.frame(
    file = character(),
    url = character(),
    offset = numeric()
  )
  server$ranges <- data.frame(
    file = character(),
    first = numeric(),
    last = numeric()
  )
  server$cut <- numeric()
  server$no_resume <- character()
  server$pages <- list()
  server$listing_failures <- 0
  server$range_answer <- "partial"
  httr2::local_mocked_responses(
    function(req) server_response(server, req),
    env = env
  )
  testthat::local_mocked_bindings(
    multi_download = function(urls, destfiles, resume = FALSE, ...) {
      server$options <- list(...)
      results <- lapply(seq_along(urls), function(i) {
        return(server_transfer(server, urls[[i]], destfiles[[i]], resume))
      })
      return(do.call(rbind, results))
    },
    .package = "curl",
    .env = env
  )
  return(server)
}

server_path <- function(url) {
  url <- utils::URLdecode(sub("[?].*$", "", url))
  if (!startsWith(url, empresasbr_source$root)) {
    return(NA_character_)
  }
  return(sub(empresasbr_source$root, "", url, fixed = TRUE))
}

serve_file <- function(server, folder, name, bytes, modified) {
  path <- file.path(server$root, folder, name)
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  writeBin(bytes, path)
  Sys.setFileTime(path, as.POSIXct(modified, tz = "UTC"))
  return(invisible(path))
}

server_bytes <- function(server, folder, name) {
  return(file_bytes(file.path(server$root, folder, name)))
}

file_bytes <- function(path) {
  return(readBin(path, "raw", file.size(path)))
}

# Dates in HTTP headers are always in English and in GMT.
http_date <- function(time) {
  return(withr::with_locale(
    c(LC_TIME = "C"),
    format(time, "%a, %d %b %Y %H:%M:%S GMT", tz = "UTC")
  ))
}

server_response <- function(server, req) {
  if (identical(req$method, "PROPFIND")) {
    return(server_listing(server, req))
  }
  return(server_range(server, req))
}

server_listing <- function(server, req) {
  path <- server_path(req$url)
  server$listings <- c(server$listings, path)
  if (sum(server$listings %in% path) <= server$listing_failures) {
    return(httr2::response(500L, url = req$url))
  }
  folder <- file.path(server$root, path)
  if (is.na(path) || !dir.exists(folder)) {
    return(httr2::response(404L, url = req$url, body = charToRaw("Not found")))
  }
  files <- list.files(folder)
  info <- file.info(c(folder, file.path(folder, files)))
  entries <- data.frame(
    name = c("", files),
    size = info$size,
    directory = info$isdir,
    modified = info$mtime
  )
  return(webdav_response(req, path, entries))
}

# A WebDAV listing. The first entry is the folder itself, with an empty name.
webdav_response <- function(req, path, entries) {
  href <- paste0(
    "/public.php/webdav/",
    sub("/*$", "/", path),
    entries$name,
    ifelse(entries$directory & nzchar(entries$name), "/", "")
  )
  props <- ifelse(
    entries$directory,
    "<d:resourcetype><d:collection/></d:resourcetype>",
    paste0(
      "<d:getcontentlength>",
      entries$size,
      "</d:getcontentlength><d:resourcetype/>"
    )
  )
  body <- paste0(
    '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">',
    paste0(
      "<d:response><d:href>",
      href,
      "</d:href><d:propstat><d:prop><d:getlastmodified>",
      http_date(entries$modified),
      "</d:getlastmodified>",
      props,
      "</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>",
      collapse = ""
    ),
    "</d:multistatus>"
  )
  return(httr2::response(207L, url = req$url, body = charToRaw(body)))
}

# Answers a GET request, which asks for some bytes of a file.
server_range <- function(server, req) {
  path <- server_path(req$url)
  source <- file.path(server$root, path)
  headers <- stats::setNames(as.list(req$headers), tolower(names(req$headers)))
  range <- parse_range(headers$range, file.size(source))
  server$ranges <- rbind(
    server$ranges,
    data.frame(file = basename(path), first = range[[1]], last = range[[2]])
  )
  # The source requires its share token as the user name.
  if (is.null(headers$authorization) && is.null(req$options$userpwd)) {
    return(httr2::response(401L, url = req$url))
  }
  if (!file.exists(source)) {
    return(httr2::response(404L, url = req$url))
  }
  if (server$range_answer == "disconnect") {
    stop("Connection reset by peer")
  }
  if (server$range_answer == "error") {
    return(httr2::response(500L, url = req$url))
  }
  if (server$range_answer == "page") {
    return(httr2::response(200L, url = req$url, body = html_page(200)))
  }
  bytes <- file_bytes(source)
  if (server$range_answer == "whole" || anyNA(range)) {
    return(httr2::response(200L, url = req$url, body = bytes))
  }
  if (server$range_answer == "other bytes") {
    range <- range - 100
  }
  total <- length(bytes) + if (server$range_answer == "other size") 1 else 0
  return(httr2::response(
    206L,
    url = req$url,
    headers = list(
      `Content-Range` = sprintf(
        "bytes %.0f-%.0f/%.0f",
        range[[1]],
        range[[2]],
        total
      )
    ),
    body = bytes[(range[[1]] + 1):(range[[2]] + 1)]
  ))
}

# The first and last bytes, counted from zero, of a header such as
# "bytes=10-19", "bytes=10-" or "bytes=-10".
parse_range <- function(header, size) {
  if (is.null(header)) {
    return(c(NA_real_, NA_real_))
  }
  parts <- regmatches(header, regexec("^bytes=([0-9]*)-([0-9]*)$", header))
  parts <- as.numeric(parts[[1]][2:3])
  if (all(is.na(parts)) || is.na(size)) {
    return(c(NA_real_, NA_real_))
  }
  if (is.na(parts[[1]])) {
    return(c(max(size - parts[[2]], 0), size - 1))
  }
  return(c(parts[[1]], min(parts[[2]], size - 1, na.rm = TRUE)))
}

server_transfer <- function(server, url, destfile, resume) {
  name <- basename(server_path(url))
  source <- file.path(server$root, server_path(url))
  offset <- if (resume && file.exists(destfile)) file.size(destfile) else 0
  server$downloads <- rbind(
    server$downloads,
    data.frame(file = name, url = url, offset = offset)
  )
  result <- data.frame(
    success = TRUE,
    status_code = if (offset > 0) 206L else 200L,
    resumefrom = offset,
    url = url,
    destfile = destfile,
    error = NA_character_
  )
  page <- NULL
  if (length(server$pages) > 0L) {
    page <- server$pages[[1]]
    server$pages <- server$pages[-1]
  }
  # curl does not write a response without the range it asked for.
  if (offset > 0 && (!is.null(page) || name %in% server$no_resume)) {
    result$success <- FALSE
    result$status_code <- 200L
    result$error <-
      "HTTP server does not seem to support byte ranges. Cannot resume."
    return(result)
  }
  if (!is.null(page)) {
    writeBin(page, destfile)
    return(result)
  }
  if (!file.exists(source)) {
    result$success <- FALSE
    result$status_code <- 404L
    result$error <- "The requested URL returned error: 404"
    return(result)
  }
  bytes <- file_bytes(source)
  end <- length(bytes)
  if (name %in% names(server$cut) && server$cut[[name]] < end) {
    end <- server$cut[[name]]
    result$success <- FALSE
    result$error <- "Timeout was reached"
  }
  if (offset == 0) {
    writeBin(bytes[seq_len(end)], destfile)
  } else if (offset < end) {
    con <- file(destfile, "ab")
    writeBin(bytes[(offset + 1):end], con)
    close(con)
  }
  if (result$success && !isFALSE(server$options$filetime)) {
    Sys.setFileTime(destfile, file.mtime(source))
  }
  return(result)
}

published_url <- "https://example.org/data"

# Publishes a local build directory at `published_url`. Manifests come from a
# mocked response. Parquet URLs in the SQL sent to DuckDB are replaced by the
# local files, because reading them needs the httpfs extension. LOAD and INSTALL
# of httpfs never reach DuckDB: `httpfs` sets how they behave, and an extension
# that is "missing" can be loaded after its installation. Returns a function
# that gives what was recorded so far: the "urls" requested, for manifests and
# Parquet, the "statements" executed, or the "connections" that executed them.
local_published_build <- function(
  dir,
  httpfs = c("installed", "missing", "install_fails", "load_fails"),
  env = parent.frame()
) {
  httpfs <- match.arg(httpfs)
  installed <- httpfs == "installed"
  record <- list(
    urls = character(),
    statements = character(),
    connections = list()
  )
  httr2::local_mocked_responses(
    function(req) {
      record$urls <<- c(record$urls, req$url)
      path <- sub(published_url, dir, req$url, fixed = TRUE)
      if (!startsWith(req$url, published_url) || !file.exists(path)) {
        return(httr2::response(404L, url = req$url))
      }
      return(httr2::response(200L, url = req$url, body = file_bytes(path)))
    },
    env = env
  )
  execute <- DBI::dbExecute
  testthat::local_mocked_bindings(
    dbExecute = function(conn, statement, ...) {
      record$statements <<- c(record$statements, statement)
      record$connections <<- c(record$connections, conn)
      if (grepl("^INSTALL\\s+'?httpfs", statement)) {
        if (httpfs == "install_fails") {
          stop(httpfs_errors[["install_fails"]], call. = FALSE)
        }
        installed <<- TRUE
        return(invisible(0))
      }
      if (grepl("^LOAD\\s+'?httpfs", statement)) {
        if (!installed) {
          stop("IO Error: Extension \"httpfs\" not found.", call. = FALSE)
        }
        if (httpfs == "load_fails") {
          stop(httpfs_errors[["load_fails"]], call. = FALSE)
        }
        return(invisible(0))
      }
      found <- regmatches(
        statement,
        gregexpr("https?://[^']+[.]parquet", statement)
      )[[1]]
      record$urls <<- c(record$urls, found)
      statement <- gsub(published_url, dir, statement, fixed = TRUE)
      return(execute(conn, statement, ...))
    },
    .package = "DBI",
    .env = env
  )
  return(function(what = "urls") record[[what]])
}

# DuckDB's errors when httpfs cannot be used. They name neither the extension
# nor its server, so a test that finds these names found them in our own text.
httpfs_errors <- c(
  install_fails = "IO Error: Failed to create directory",
  load_fails = "Invalid Input Error: The metadata at the end is invalid"
)
