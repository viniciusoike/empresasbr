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

test_that("a short word that is not in the list is found", {
  has_short_word <- local_rules()$has_short_word
  names <- c("JB", "J.B.", "J B", "JB2", "2JB", "J-B", "J&B", "J'B", "JBX")
  for (name in names) {
    expect_true(has_short_word(paste(name, "COMERCIO LTDA")), info = name)
  }
  # The trade name counts too.
  expect_true(has_short_word(c("PADARIA CENTRAL LTDA", "PADARIA JB")))
  expect_false(has_short_word(c("LAR E SOL IMP. E EXP. LTDA - ME", NA)))
  expect_false(has_short_word("PADARIA DO ACRE S/A"))
  expect_false(has_short_word("POSTO 24 HORAS LTDA"))
  # A longer word without vowels can only be read as letters.
  expect_true(has_short_word("FBTS COMERCIO LTDA"))
  # A legal form that is not the last word can be initials.
  expect_true(has_short_word("SA COMERCIO LTDA"))
  expect_true(has_short_word("PADARIA ME LTDA"))
})

test_that("a word of four or five letters of the initials of a partner counts", {
  has_initials <- local_rules()$has_initials
  partner <- "FULANA BELTRANA SICRANA DE TAL SOUZA"
  expect_true(has_initials("FBSTS COMERCIO LTDA", partner))
  expect_true(has_initials("FBSDT COMERCIO LTDA", partner))
  expect_true(has_initials("BSTS COMERCIO LTDA", partner))
  expect_true(has_initials("FBST3 COMERCIO LTDA", partner))
  expect_false(has_initials("FTSB COMERCIO LTDA", partner))
  expect_false(has_initials("COMERCIO LTDA", partner))
})

test_that("the first initials of the partners count in any order", {
  has_initials <- local_rules()$has_initials
  partners <- c("FULANA TAL", "BELTRANA TAL", "SICRANA TAL", "ANA TAL")
  expect_true(has_initials("SBFA COMERCIO LTDA", partners))
  expect_true(has_initials("FABS COMERCIO LTDA", partners))
  expect_false(has_initials("FBXA COMERCIO LTDA", partners))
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
