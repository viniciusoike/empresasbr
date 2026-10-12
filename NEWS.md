# cnpjr 0.0.0.9000

* Added `cnpj_months()`, `cnpj_files()` and `cnpj_download()`. Downloads run
  in parallel, resume partial files, retry incomplete ones and check sizes
  against the source listing. Files are cached by month under
  `tools::R_user_dir()` by default.
* Preserved transport error causes after source retries and checked ZIP CRC
  integrity before source-spike extraction.
* Added source schemas and edge-case CSV fixtures for the nine roadmap tables.
* Added an opt-in source spike for WebDAV listing, download resume and faithful
  Parquet conversion, plus package checks and formatting in GitHub Actions.
