# A local stand-in for the file server of the Receita Federal. Tests put files
# in it with a modified time; it answers the WebDAV listing requests of httr2
# and the downloads of curl::multi_download() from those files. Nothing
# reaches the network, and a request for an unknown path returns HTTP 404.
#
# `server$listings` holds the folders listed, `server$downloads` one row per
# file requested, with the byte where the transfer started, and
# `server$options` the other arguments of the last curl::multi_download() call.
# `server$cut` makes transfers fail: a named number of bytes per file. As in
# curl, a complete file gets the modified time of the source, unless the
# `filetime` option is FALSE.
local_source_server <- function(env = parent.frame()) {
  server <- new.env()
  server$root <- withr::local_tempdir(.local_envir = env)
  server$listings <- character()
  server$downloads <- data.frame(
    file = character(),
    url = character(),
    offset = numeric()
  )
  server$cut <- numeric()
  httr2::local_mocked_responses(
    function(req) server_listing(server, req),
    env = env
  )
  testthat::local_mocked_bindings(
    multi_download = function(urls, destfiles, resume = FALSE, ...) {
      server$options <- list(...)
      results <- lapply(seq_along(urls), function(i) {
        result <- server_transfer(server, urls[[i]], destfiles[[i]], resume)
        if (result$success && !isFALSE(server$options$filetime)) {
          source <- file.path(server$root, server_path(urls[[i]]))
          Sys.setFileTime(destfiles[[i]], file.mtime(source))
        }
        return(result)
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

server_listing <- function(server, req) {
  path <- server_path(req$url)
  server$listings <- c(server$listings, path)
  folder <- file.path(server$root, path)
  if (
    !identical(req$method, "PROPFIND") || is.na(path) || !dir.exists(folder)
  ) {
    return(httr2::response(404L, url = req$url, body = charToRaw("Not found")))
  }
  entries <- list.files(folder)
  info <- file.info(c(folder, file.path(folder, entries)))
  # The first entry is the folder itself, as in WebDAV.
  href <- paste0(
    "/public.php/webdav/",
    sub("/*$", "/", path),
    c("", entries),
    ifelse(info$isdir & c(FALSE, rep(TRUE, length(entries))), "/", "")
  )
  props <- ifelse(
    info$isdir,
    "<d:resourcetype><d:collection/></d:resourcetype>",
    paste0(
      "<d:getcontentlength>",
      info$size,
      "</d:getcontentlength><d:resourcetype/>"
    )
  )
  body <- paste0(
    '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">',
    paste0(
      "<d:response><d:href>",
      href,
      "</d:href><d:propstat><d:prop><d:getlastmodified>",
      http_date(info$mtime),
      "</d:getlastmodified>",
      props,
      "</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>",
      collapse = ""
    ),
    "</d:multistatus>"
  )
  return(httr2::response(207L, url = req$url, body = charToRaw(body)))
}

server_transfer <- function(server, url, destfile, resume) {
  name <- basename(server_path(url))
  source <- file.path(server$root, server_path(url))
  offset <- if (resume && file.exists(destfile)) file.size(destfile) else 0
  server$downloads <- rbind(
    server$downloads,
    data.frame(file = name, url = url, offset = offset)
  )
  if (!file.exists(source)) {
    return(data.frame(
      success = FALSE,
      status_code = 404L,
      destfile = destfile,
      error = "The requested URL returned error: 404"
    ))
  }
  bytes <- file_bytes(source)
  end <- length(bytes)
  failed <- name %in% names(server$cut) && server$cut[[name]] < end
  if (failed) {
    end <- server$cut[[name]]
  }
  if (offset == 0) {
    writeBin(bytes[seq_len(end)], destfile)
  } else if (offset < end) {
    con <- file(destfile, "ab")
    writeBin(bytes[(offset + 1):end], con)
    close(con)
  }
  return(data.frame(
    success = !failed,
    status_code = if (failed) NA_integer_ else 200L,
    destfile = destfile,
    error = if (failed) "Timeout was reached" else NA_character_
  ))
}

published_url <- "https://example.org/data"

# Publishes a local build directory at `published_url`. Manifests come from a
# mocked response. Parquet URLs in the SQL sent to DuckDB are replaced by the
# local files, because reading them needs the httpfs extension. Returns a
# function that gives the URLs requested so far, for manifests and Parquet.
local_published_build <- function(dir, env = parent.frame()) {
  urls <- character()
  httr2::local_mocked_responses(
    function(req) {
      urls <<- c(urls, req$url)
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
      found <- regmatches(
        statement,
        gregexpr("https?://[^']+[.]parquet", statement)
      )[[1]]
      urls <<- c(urls, found)
      statement <- gsub(published_url, dir, statement, fixed = TRUE)
      return(execute(conn, statement, ...))
    },
    .package = "DBI",
    .env = env
  )
  return(function() urls)
}
