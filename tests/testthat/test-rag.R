test_that("sd_retrieve_context() palauttaa NULL kun store on NULL", {
  x <- new_sd_data(data.frame(a = 1:5), meta = list(labels = list(a = "Muuttuja A")))
  expect_null(sd_retrieve_context(x))
  expect_null(sd_retrieve_context(x, store = NULL))
})

test_that("sd_retrieve_context() vaatii sd_data- tai sd_summary-olion", {
  skip_if_not_installed("ragnar")
  store <- ragnar::ragnar_store_create(
    embed = \(x) matrix(stats::runif(10 * length(x)), nrow = length(x), ncol = 10),
    version = 1
  )
  expect_error(sd_retrieve_context(list(), store = store), "sd_data")
})

test_that("sd_retrieve_context() hakee ja muotoilee osumat sd_data-oliolle", {
  skip_if_not_installed("ragnar")
  store <- ragnar::ragnar_store_create(
    embed = \(x) matrix(stats::runif(10 * length(x)), nrow = length(x), ncol = 10),
    version = 1
  )
  ragnar::ragnar_store_insert(
    store,
    data.frame(text = "Testimateriaalia muuttujasta A.", origin = "testi.txt", hash = "1")
  )
  ragnar::ragnar_store_build_index(store)

  x <- new_sd_data(data.frame(a = 1:5), meta = list(labels = list(a = "Muuttuja A")))
  tausta <- sd_retrieve_context(x, store, top_k = 1)

  expect_type(tausta, "character")
  expect_match(tausta, "Testimateriaalia", fixed = TRUE)
  expect_match(tausta, "testi.txt", fixed = TRUE)
})

test_that("sd_retrieve_context() toimii myos sd_summary-oliolle", {
  skip_if_not_installed("ragnar")
  store <- ragnar::ragnar_store_create(
    embed = \(x) matrix(stats::runif(10 * length(x)), nrow = length(x), ncol = 10),
    version = 1
  )
  ragnar::ragnar_store_insert(
    store,
    data.frame(text = "Testimateriaalia muuttujasta A.", origin = "testi.txt", hash = "1")
  )
  ragnar::ragnar_store_build_index(store)

  x <- new_sd_data(
    data.frame(a = 1:5),
    meta = list(roles = c(a = "continuous"), labels = list(a = "Muuttuja A"))
  )
  s <- sd_summarise(x)
  tausta <- sd_retrieve_context(s, store, top_k = 1)

  expect_match(tausta, "Testimateriaalia", fixed = TRUE)
})

test_that("sd_build_prompt() ja sd_build_roxygen_prompt() lisaavat context-lohkon kun annettu", {
  x <- new_sd_data(
    data.frame(a = 1:5),
    meta = list(roles = c(a = "continuous"), labels = list(a = "Muuttuja A"))
  )
  s <- sd_summarise(x)

  kehote <- sd_build_prompt(s, context = "Tausta-aineisto tahan.")
  expect_match(kehote, "TAUSTA-AINEISTO", fixed = TRUE)
  expect_match(kehote, "Tausta-aineisto tahan.", fixed = TRUE)

  kehote_ilman <- sd_build_prompt(s)
  expect_false(grepl("TAUSTA-AINEISTO", kehote_ilman, fixed = TRUE))

  kehote_rox <- sd_build_roxygen_prompt(x, "testidata", context = "Tausta-aineisto tahan.")
  expect_match(kehote_rox, "TAUSTA-AINEISTO", fixed = TRUE)

  kehote_rox_ilman <- sd_build_roxygen_prompt(x, "testidata")
  expect_false(grepl("TAUSTA-AINEISTO", kehote_rox_ilman, fixed = TRUE))
})

test_that("sd_document() ja sd_generate_roxygen() tarkistavat syotteen store = NULL -oletuksella samoin kuin ennen", {
  expect_error(sd_document(list(), store = NULL), "sd_data")
  expect_error(sd_generate_roxygen(data.frame(a = 1), "x", store = NULL), "sd_data")
})

# --- own_entry ja skip_empty -------------------------------------------------

luo_testivarasto_ <- function() {
  store <- ragnar::ragnar_store_create(
    embed = \(x) matrix(stats::runif(10 * length(x)), nrow = length(x), ncol = 10),
    version = 1
  )
  ragnar::ragnar_store_insert(
    store,
    data.frame(
      text = paste0(
        "aaa - Ensimmainen muuttuja\n Type   Code\n Question   Kysymys A\n\n",
        "  bbb - Toinen muuttuja\n Type   Code\n Question   Kysymys B\n\n",
        "  ccc - Kolmas muuttuja\n Type   Code\n Question   Kysymys C"
      ),
      origin = "liite.pdf",
      hash = "1"
    )
  )
  ragnar::ragnar_store_build_index(store)
  store
}

test_that("sd_retrieve_context(own_entry = TRUE) palauttaa vain muuttujan oman merkinnan", {
  skip_if_not_installed("ragnar")
  store <- luo_testivarasto_()
  x <- new_sd_data(
    data.frame(bbb = 1:5),
    meta = list(labels = list(bbb = "Toinen muuttuja"))
  )

  tausta <- sd_retrieve_context(x, store, top_k = 1, own_entry = TRUE)

  expect_match(tausta, "bbb - Toinen muuttuja", fixed = TRUE)
  expect_match(tausta, "Kysymys B", fixed = TRUE)
  expect_match(tausta, "liite.pdf", fixed = TRUE)
  expect_false(grepl("Kysymys A", tausta, fixed = TRUE))
  expect_false(grepl("Kysymys C", tausta, fixed = TRUE))
})

test_that("sd_retrieve_context(own_entry = TRUE) palauttaa NULL, kun merkintaa ei loydy", {
  skip_if_not_installed("ragnar")
  store <- luo_testivarasto_()
  x <- new_sd_data(
    data.frame(zzz = 1:5),
    meta = list(labels = list(zzz = "Tuntematon"))
  )
  expect_null(sd_retrieve_context(x, store, own_entry = TRUE))
})

test_that("sd_retrieve_context() ohittaa muuttujat, joilla ei ole voimassa olevia arvoja", {
  skip_if_not_installed("ragnar")
  store <- luo_testivarasto_()
  x <- new_sd_data(
    data.frame(aaa = 1:5, bbb = NA_integer_),
    meta = list(labels = list(aaa = "Ensimmainen muuttuja", bbb = "Toinen muuttuja"))
  )

  oletus <- sd_retrieve_context(x, store, top_k = 1, own_entry = TRUE)
  expect_match(oletus, "Kysymys A", fixed = TRUE)
  expect_false(grepl("Kysymys B", oletus, fixed = TRUE))

  kaikki <- sd_retrieve_context(
    x, store, top_k = 1, own_entry = TRUE, skip_empty = FALSE
  )
  expect_match(kaikki, "Kysymys B", fixed = TRUE)

  # Pelkka tyhja muuttuja: ei taustaa lainkaan.
  vain_tyhja <- new_sd_data(
    data.frame(bbb = NA_integer_),
    meta = list(labels = list(bbb = "Toinen muuttuja"))
  )
  expect_null(sd_retrieve_context(vain_tyhja, store, own_entry = TRUE))
})

test_that("sd_retrieve_context() ohittaa tyhjat muuttujat myos sd_summary-oliolla", {
  skip_if_not_installed("ragnar")
  store <- luo_testivarasto_()
  s <- structure(
    list(variables = list(
      list(name = "aaa", label = "Ensimmainen muuttuja", n_valid = 5L),
      list(name = "bbb", label = "Toinen muuttuja", n_valid = 0L)
    )),
    class = "sd_summary"
  )
  tausta <- sd_retrieve_context(s, store, top_k = 1, own_entry = TRUE)
  expect_match(tausta, "Kysymys A", fixed = TRUE)
  expect_false(grepl("Kysymys B", tausta, fixed = TRUE))
})
