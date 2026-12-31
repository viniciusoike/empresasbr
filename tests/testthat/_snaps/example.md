# cnpj_build() and cnpj_download() refuse the example folder

    Code
      cnpj_build(tables = "motivos")
    Condition
      Error in `cnpj_build()`:
      ! `dir` cannot be the example data of the package.
      i Copy the files you need to a temporary directory, such as `file.path(tempdir(), "cnpj")`, and use that.

