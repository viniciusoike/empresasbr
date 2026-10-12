# a failed listing cannot masquerade as an empty success

    Code
      cnpj_source_listing(max_tries = 2, backoff = function(n) 0)
    Condition
      Error in `cnpj_source_listing()`:
      ! The CNPJ source did not return a valid WebDAV 207 listing after 2 attempts (HTTP 200).

# download failures and wrong sizes are rejected

    Code
      cnpj_check_download(data.frame(success = TRUE, status_code = 200L), path, 5)
    Condition
      Error in `cnpj_check_download()`:
      ! The downloaded file does not match the WebDAV size (5 bytes).

---

    Code
      cnpj_check_download(data.frame(success = FALSE, status_code = 200L), path, 4)
    Condition
      Error in `cnpj_check_download()`:
      ! The CNPJ download failed; keep the partial file and retry.

