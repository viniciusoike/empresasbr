# The name rules of data-raw/example-data.R, written in R. The script applies
# the rules in SQL to thousands of companies and uses these functions to check
# the companies it selected, so an error in the SQL does not hide itself.
# tests/testthat/test-example-rules.R tests them.

# Words that do not count when two names are compared.
particles <- c("DE", "DA", "DO", "DAS", "DOS", "D", "DI", "DEL", "E")
legal_forms <- c("LTDA", "SA", "ME", "EPP", "EIRELI")

# The words of names, in capitals and without accents. `S/A`, `S.A.` and `S A`
# are written as one word.
split_words <- function(names) {
  names <- names[!is.na(names)]
  names <- toupper(iconv(names, "UTF-8", "ASCII//TRANSLIT"))
  names <- gsub("\\bS\\s*[./ ]\\s*A\\b", "SA", names)
  # macOS writes accents as punctuation, as in `JOS'E`.
  names <- gsub("['`^~\"]", "", names)
  words <- unlist(strsplit(names, "[^A-Z0-9]+"))
  return(words[nzchar(words)])
}

# The words that count in a comparison.
name_words <- function(names) {
  return(setdiff(split_words(names), c(particles, legal_forms)))
}

# Whether the names of a company share a word with the names of its partners. A
# word of four letters or more also counts inside a longer word.
shares_word <- function(company, partners) {
  own <- name_words(company)
  other <- name_words(partners)
  inside <- function(short, long) {
    short <- short[nchar(short) >= 4]
    found <- vapply(
      short,
      function(word) any(grepl(word, long, fixed = TRUE)),
      logical(1)
    )
    return(any(found))
  }
  return(
    any(own %in% other) || inside(own, other) || inside(other, own)
  )
}

# The initials of one name, with and without particles.
name_initials <- function(name) {
  words <- split_words(name)
  initials <- function(words) paste(substr(words, 1, 1), collapse = "")
  return(c(initials(words), initials(words[!words %in% particles])))
}

sort_letters <- function(words) {
  return(vapply(
    strsplit(words, ""),
    function(letters) paste(sort(letters), collapse = ""),
    character(1)
  ))
}

# Whether the names of a company have a word with the initials of a person who
# is a partner, or with the first letters of the names of all of them, in any
# order. The word has 2 to 5 letters, and digits in it do not count. A word of
# three letters or more can also be a part of the initials.
has_initials <- function(company, people) {
  tokens <- gsub("[0-9]", "", name_words(company))
  tokens <- setdiff(tokens, c(particles, legal_forms))
  tokens <- tokens[nchar(tokens) >= 2 & nchar(tokens) <= 5]
  people <- unique(people[!is.na(people) & nzchar(people)])
  full <- unlist(lapply(people, name_initials))
  first <- vapply(people, function(x) substr(split_words(x)[1], 1, 1), "")
  together <- sort_letters(paste(first, collapse = ""))
  part <- vapply(
    tokens[nchar(tokens) >= 3],
    function(token) any(grepl(token, full, fixed = TRUE)),
    logical(1)
  )
  return(
    any(tokens %in% full) ||
      any(part) ||
      any(sort_letters(tokens) %in% together)
  )
}

# The first eight characters of a CNPJ. They can be letters since July 2026.
cnpj_root <- function(cnpj) {
  known <- grepl(
    "^[0-9A-Z]{2}[.][0-9A-Z]{3}[.][0-9A-Z]{3}/[0-9A-Z]{4}-[0-9]{2}$",
    cnpj
  )
  if (!all(known)) {
    cli::cli_abort("{sum(!known)} CNPJ{?s} {?has/have} an unknown format.")
  }
  return(substr(gsub("[./-]", "", cnpj), 1, 8))
}

# Whether a company has a word that looks like the name of a person. `counts`
# has how often each word is in the names of people and of companies, and
# `common_names` the names of people that also count inside a rare word.
# `places` are names whose words are allowed.
like_person <- function(
  company,
  places,
  counts,
  common_names,
  max_person_share,
  min_common
) {
  words <- setdiff(name_words(company), c("A", "O", split_words(places)))
  counts <- counts[match(words, counts$word), ]
  if (anyNA(counts$word)) {
    cli::cli_abort(
      "{sum(is.na(counts$word))} word{?s} {?was/were} not counted."
    )
  }
  is_name <- counts$person > max_person_share * counts$company
  rare <- words[counts$company < min_common]
  has_name <- vapply(
    common_names,
    function(name) any(grepl(name, rare, fixed = TRUE)),
    logical(1)
  )
  return(any(grepl("^[A-Z]$", words)) || any(is_name) || any(has_name))
}

# Whether a name can hold a document or a phone number, or has the control
# characters of broken accents.
has_odd_text <- function(names) {
  names <- names[!is.na(names)]
  return(any(
    nchar(gsub("[^0-9]", "", names)) >= 5 |
      grepl("^[0-9A-Z]{2}[.][0-9A-Z]{3}[.][0-9A-Z]{3}", names) |
      grepl("[\\x01-\\x1f\\x7f-\\x9f@]", names, perl = TRUE)
  ))
}
