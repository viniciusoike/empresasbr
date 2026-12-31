# The name rules of data-raw/example-data.R. That folder is not in the built
# package, so these tests run only in the repository.

local_rules <- function() {
  path <- test_path("..", "..", "data-raw", "example-rules.R")
  skip_if_not(dir.exists(dirname(path)), "data-raw is not in the built package")
  rules <- new.env(parent = asNamespace("empresasbr"))
  sys.source(path, envir = rules)
  return(rules)
}

test_that("a shared word counts whole or inside a longer word", {
  shares_word <- local_rules()$shares_word
  expect_true(shares_word("PADARIA FULANA LTDA", "Beltrana Fulana"))
  expect_true(shares_word("FULANATEC LTDA", "FULANA DE TAL"))
  expect_true(shares_word("FULA COMERCIO LTDA", "FULANA DE TAL"))
  expect_true(shares_word("PADARIA JOSE LTDA", "JOS\u00c9 DE TAL"))
  # Particles, legal forms and short parts of words do not count.
  expect_false(shares_word("CASA DE PAES LTDA", "FULANA DE TAL"))
  expect_false(shares_word("PADARIA S/A", "HOLDING S.A."))
  expect_false(shares_word("METALICA LTDA", "FULANA DE TAL"))
})

test_that("the initials of a partner count with and without particles", {
  has_initials <- local_rules()$has_initials
  expect_true(has_initials("FBT COMERCIO LTDA", "FULANA BELTRANA DE TAL"))
  expect_true(has_initials("FBDT COMERCIO LTDA", "FULANA BELTRANA DE TAL"))
  expect_true(has_initials("FBT3 COMERCIO LTDA", "FULANA BELTRANA DE TAL"))
  expect_false(has_initials("FTB COMERCIO LTDA", "FULANA BELTRANA DE TAL"))
  expect_false(has_initials("COMERCIO LTDA", "FULANA BELTRANA DE TAL"))
})

test_that("three letters or more in a row of the initials count", {
  has_initials <- local_rules()$has_initials
  partner <- "FULANA BELTRANA SICRANA DE TAL"
  expect_true(has_initials("FBS COMERCIO LTDA", partner))
  expect_true(has_initials("BST COMERCIO LTDA", partner))
  expect_false(has_initials("FST COMERCIO LTDA", partner))
  expect_false(has_initials("BS COMERCIO LTDA", partner))
})

test_that("the first initials of the partners count in any order", {
  has_initials <- local_rules()$has_initials
  partners <- c("FULANA DE TAL", "BELTRANA SOUZA", "SICRANA SOUZA")
  expect_true(has_initials("SBF COMERCIO LTDA", partners))
  expect_true(has_initials("FBS COMERCIO LTDA", partners))
  expect_false(has_initials("FBX COMERCIO LTDA", partners))
  # Legal forms are not initials.
  expect_false(has_initials("COMERCIO SA", c("SICRANA SOUZA", "ANA DE TAL")))
})

test_that("a CNPJ root keeps letters and an unknown format stops", {
  cnpj_root <- local_rules()$cnpj_root
  expect_identical(
    cnpj_root(c("12.ABC.345/01DE-35", "00.000.000/0001-91")),
    c("12ABC345", "00000000")
  )
  expect_error(cnpj_root("12.ABC.345"), "format")
  expect_error(cnpj_root(NA_character_), "format")
})

test_that("a word that is more common in the names of people is found", {
  rules <- local_rules()
  counts <- data.frame(
    word = c("FULANA", "PADARIA", "CIDADE", "FULANATEC", "F"),
    person = c(50000, 2, 30000, 0, 0),
    company = c(100, 90000, 100, 1, 90000)
  )
  like_person <- function(name, places = character()) {
    return(rules$like_person(
      name,
      places = places,
      counts = counts,
      common_names = "FULANA",
      max_person_share = 0.1,
      min_common = 5000
    ))
  }
  expect_false(like_person("PADARIA LTDA"))
  expect_true(like_person("PADARIA FULANA LTDA"))
  expect_true(like_person("FULANATEC LTDA"))
  expect_true(like_person("PADARIA F LTDA"))
  expect_true(like_person("CIDADE"))
  expect_false(like_person("PADARIA CIDADE", places = "Cidade"))
  # A word that was never counted cannot be checked.
  expect_error(like_person("NOVA LTDA"), "counted")
})

test_that("names with documents or broken characters are found", {
  has_odd_text <- local_rules()$has_odd_text
  expect_false(has_odd_text(c("PADARIA 24 HORAS LTDA", NA)))
  expect_true(has_odd_text("FULANA 123.456.789-09"))
  expect_true(has_odd_text("12.ABC.345 FULANA"))
  expect_true(has_odd_text("PADARIA \u0081 LTDA"))
  expect_true(has_odd_text("fulana@example.com"))
})
