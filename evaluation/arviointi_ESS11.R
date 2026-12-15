# =============================================================================
# SurveyDokum-arviointi ESS11 Suomi -aineistolla (pieni arviointi artikkeliin)
#
# Tila: ajettu artikkelia varten; tulokset kansiossa tulokset_ESS11.
#       Savutesti: N_AJOT <- 1; KIELET <- "fi"; EHDOT <- "ei_rag"
#       Tallenna ja avaa UTF-8-koodauksella.
#
# Ajo: avaa PAPERI.Rproj ja source("arviointi_ESS11.R", encoding = "UTF-8")
#
# Mita mitataan:
#   1. Roolintunnistus (R): vastaako sd_detect_roles() ESS11_muuttujat.csv:n
#      odotettuja rooleja? -> tulokset_ESS11/roolivertailu.csv
#   2. Lukujen jaljitettavyys (R): kuinka suuri osa LLM:n tuottamista luvuista
#      loytyy yhteenvedosta, on siita johdettavissa tai RAG-kontekstista.
#      -> mittarit_ajoittain.csv, mittarit_ehdoittain.csv, luvut_tarkistus.csv
#   3. Ehtovertailu: A = ilman RAG:ia, B = RAG:n kanssa (sama malli, siemen,
#      lampotila), kielet fi ja en, N_AJOT toistoa.
#   4. Toistettavuus: sama siemen + sama malli -> sama teksti? (toistotesti.txt)
#   5. Ihmisarviointilomake -> arviointilomake.csv (kaksi arvioijaa)
# =============================================================================
devtools::load_all("path/to/SurveyDokum")   # MUOKKAA: paketin polku
library(SurveyDokum)   # tai devtools::load_all("path/to/SurveyDokum")   # MUOKKAA: paketin polku
library(ellmer)

# --- 1. Asetukset ---------------------------------------------------------------
#MALLI       <- "gemma3:12b"
MALLI <- "gemma3-12b-16k"
#N_AJOT <- 1 
#KIELET <- "fi"
#EHDOT <- "rag"
#TOISTOTESTI <- FALSE
KIELET      <- c("fi", "en")
EHDOT       <- c("ei_rag", "rag")
N_AJOT      <- 3
LAMPOTILA   <- 0.3      # >0, jotta toistojen vaihtelu on mitattavissa
NUM_CTX     <- 16384    # Ollaman kontekstikoko (tokenit); oletus ~2048 katkaisee kehotteen
SIEMEN      <- 2026     # ajon i siemen = SIEMEN + i (tallennetaan lokiin)
TOP_K       <- 2
STORE_POLKU <- "path/to/ess11_prototyyppi.ragnar.duckdb"   # MUOKKAA: RAG-tietokannan polku
KANSIO      <- "tulokset_ESS11"
TOISTOTESTI <- TRUE

dir.create(KANSIO, showWarnings = FALSE)
options(ellmer_timeout_s = 3600)

kirjoita <- function(x, polku) {
  con <- file(polku, open = "w", encoding = "UTF-8")
  on.exit(close(con))
  writeLines(if (is.null(x)) "" else x, con)
}
lue <- function(polku) {
  paste(readLines(polku, encoding = "UTF-8", warn = FALSE), collapse = "\n")
}

# --- 2. Lukujen jaljitettavyys -----------------------------------------------
# Poimii tekstista luvut (ei kirjainten tai numeroiden vieressa olevia, esim.
# "ESS11", "gemma3"). Merkki (-) ohitetaan: verrataan itseisarvoja.
poimi_luvut <- function(teksti) {
  teksti <- gsub("(?<=\\d)[\u00a0\u202f ](?=\\d{3}(?!\\d))", "", teksti, perl = TRUE)
  tok <- regmatches(
    teksti,
    gregexpr("(?<![\\p{L}\\d_])\\d+(?:[.,]\\d+)?(?![\\p{L}\\d_])", teksti, perl = TRUE)
  )[[1]]
  if (length(tok) == 0) {
    return(data.frame(token = character(0), arvo = numeric(0), des = integer(0)))
  }
  data.frame(
    token = tok,
    arvo  = as.numeric(sub(",", ".", tok)),
    des   = ifelse(grepl("[.,]", tok), nchar(sub("^\\d+[.,]", "", tok)), 0L),
    stringsAsFactors = FALSE
  )
}

# Luokat: yhteenveto (loytyy sellaisenaan) > johdettu (esim. prosentti
# jakaumasta, pyoristys sallittu) > konteksti (RAG-teksti) > tukematon
luokittele_luvut <- function(vastaus, lahdeteksti, johdetut = numeric(0),
                             kontekstiteksti = "") {
  v <- poimi_luvut(vastaus)
  if (nrow(v) == 0) {
    v$luokka <- character(0)
    return(v)
  }
  S <- poimi_luvut(lahdeteksti)$arvo
  K <- if (nzchar(kontekstiteksti)) poimi_luvut(kontekstiteksti)$arvo else numeric(0)
  tasmaa <- function(x, des, lahde, pyoristys) {
    if (!length(lahde)) return(FALSE)
    tol <- if (pyoristys || des > 0) 0.5 * 10^(-des) + 1e-9 else 1e-9
    any(abs(x - lahde) <= tol)
  }
  v$luokka <- vapply(seq_len(nrow(v)), function(i) {
    x <- v$arvo[i]; d <- v$des[i]
    if (tasmaa(x, d, S, FALSE)) "yhteenveto"
    else if (tasmaa(x, d, johdetut, TRUE)) "johdettu"
    else if (tasmaa(x, d, K, FALSE)) "konteksti"
    else "tukematon"
  }, character(1))
  v
}

# Yhteenvedosta johdettavissa olevat luvut: validit, puuttuvien osuus,
# jakauman osuudet (n:sta ja validien osuudesta) seka vierekkaisten luokkien summat.
johdetut_luvut <- function(yhteenveto) {
  out <- numeric(0)
  for (v in yhteenveto$variables) {
    n <- v$n; nm <- v$n_missing
    if (is.null(n) || is.null(nm)) next
    nv <- n - nm
    out <- c(out, nv, nm / n * 100, nm / n)
    for (el in v) {
      if (is.numeric(el) && length(el) > 1 && all(el >= 0, na.rm = TRUE)) {
        c1 <- as.numeric(el)
        out <- c(out, c1 / n * 100, c1 / nv * 100)
        pari <- c1[-length(c1)] + c1[-1]
        out <- c(out, pari, pari / n * 100, pari / nv * 100)
      }
    }
  }
  unique(out[is.finite(out)])
}

testaa_luvut <- function() {
  lahde <- "n = 200. Keskiarvo: 3.45. Jakauma: 1 = 30, 2 = 170"
  vastaus <- "n oli 200 ja 15 % valitsi vaihtoehdon 1; keskiarvo 3,45; mediaani 4,2."
  r <- luokittele_luvut(vastaus, lahde, johdetut = c(15, 85))
  stopifnot(identical(
    r$luokka, c("yhteenveto", "johdettu", "yhteenveto", "yhteenveto", "tukematon")
  ))
  stopifnot(poimi_luvut("Vastaajia 1 563 ja ESS11")$arvo == 1563)
  message("testaa_luvut(): OK")
  invisible(TRUE)
}
testaa_luvut()

# --- 3. Aineisto ja roolintunnistus -----------------------------------------
muuttujat <- read.csv("ESS11_muuttujat.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
load("ESS11_FI.Rda")                       # -> ESS11_FI (haven-labelled)
stopifnot(all(muuttujat$muuttuja %in% names(ESS11_FI)))

# Huom: aineisto on luettu haven::read_sav():lla oletusasetuksin, jolloin
# kayttajan maarittelemat puuttuvien koodit (ESS: 77, 88, 99 jne.) on jo
# muutettu NA:ksi. Tama arviointi ei siis testaa sd_set_missing()-vaihetta.
aineisto <- SurveyDokum:::new_sd_data(ESS11_FI[muuttujat$muuttuja])
# Labelit on jo talletettu aineisto$meta:an; puhdista sarakkeet aritmetiikkaa varten
aineisto$data <- haven::zap_labels(haven::zap_label(aineisto$data))
aineisto <- SurveyDokum:::sd_detect_roles(aineisto)
roolit   <- unlist(aineisto$meta$roles)

roolivertailu <- data.frame(
  muuttuja = muuttujat$muuttuja,
  odotettu = muuttujat$odotettu_rooli,
  havaittu = unname(roolit[muuttujat$muuttuja]),
  stringsAsFactors = FALSE
)
roolivertailu$oikein <- roolivertailu$odotettu == roolivertailu$havaittu
write.csv(roolivertailu, file.path(KANSIO, "roolivertailu.csv"), row.names = FALSE)
cat("Roolit oikein:", sum(roolivertailu$oikein, na.rm = TRUE), "/", nrow(roolivertailu), "\n")
print(roolivertailu[!roolivertailu$oikein | is.na(roolivertailu$oikein), ])

yhteenveto <- sd_summarise(aineisto)
lahdeteksti <- format(yhteenveto)
kirjoita(lahdeteksti, file.path(KANSIO, "yhteenveto.txt"))

# --- 4. Generointi ----------------------------------------------------------------
# Jarjestelmakehotteet kopioitu sd_document():sta (R/llm.R), jotta voidaan
# kiinnittaa lampotila ja siemen. Korvataan paketin params-argumentilla, kun
# sellainen lisataan.
JARJ_KEHOTE <- list(
  fi = paste(
    "Olet asiantuntija kyselytutkimusdatan dokumentoinnissa.",
    "Kirjoitat selkeitä, ammattimaisia dokumentaatioita suomeksi.",
    "Käytät sinulle annettuja tilastotietoja sellaisenaan",
    "\u2014 älä keksi uusia lukuja."
  ),
  en = paste(
    "You are an expert in survey research data documentation.",
    "You write clear, professional documentation in English.",
    "You use the statistics given to you as-is",
    "-- you do not invent new figures."
  )
)

store <- NULL
if ("rag" %in% EHDOT) {
  if (!file.exists(STORE_POLKU)) {
    stop("RAG-tietovarastoa ei löydy: ", STORE_POLKU,
         "\nRakenna se ensin: aja RAG_testaus/prototype_ragnar.R ",
         "(force_rebuild <- TRUE).")
  }
  store <- ragnar::ragnar_store_connect(STORE_POLKU)
}

aja_yksi <- function(kieli, ehto, ajo, id_lisa = "") {
  id <- sprintf("%s_%s_ajo%d%s", kieli, ehto, ajo, id_lisa)
  vastaus_polku <- file.path(KANSIO, paste0("vastaus_", id, ".txt"))
  if (file.exists(vastaus_polku)) {
    message("Ohitetaan (on jo): ", id)
    return(invisible(NULL))
  }
  message("Ajetaan: ", id)
  konteksti <- if (ehto == "rag") sd_retrieve_context(yhteenveto, store, top_k = TOP_K) else NULL
  kehote <- sd_build_prompt(yhteenveto, language = kieli, context = konteksti)
  siemen <- SIEMEN + ajo

  chat <- ellmer::chat_ollama(
    system_prompt = JARJ_KEHOTE[[kieli]],
    model  = MALLI,
    params = ellmer::params(temperature = LAMPOTILA, seed = siemen, num_ctx = NUM_CTX)
  )
  t0 <- Sys.time()
  teksti <- chat$chat(kehote, echo = "none")
  sek <- as.numeric(difftime(Sys.time(), t0, units = "secs"))

  tok <- tryCatch(chat$get_tokens(), error = function(e) NULL)
  tok_in  <- if (!is.null(tok) && "input"  %in% names(tok)) sum(tok$input,  na.rm = TRUE) else NA
  tok_out <- if (!is.null(tok) && "output" %in% names(tok)) sum(tok$output, na.rm = TRUE) else NA

  kirjoita(kehote,    file.path(KANSIO, paste0("kehote_", id, ".txt")))
  kirjoita(konteksti, file.path(KANSIO, paste0("konteksti_", id, ".txt")))
  kirjoita(teksti,    vastaus_polku)

  rivi <- data.frame(
    id = id, kieli = kieli, ehto = ehto, ajo = ajo, siemen = siemen,
    lampotila = LAMPOTILA, malli = MALLI,
    kehote_merkkeja = nchar(kehote),
    konteksti_merkkeja = if (is.null(konteksti)) 0L else nchar(konteksti),
    tokenit_sisaan = tok_in, tokenit_ulos = tok_out, sekuntia = round(sek)
  )
  loki <- file.path(KANSIO, "ajoloki.csv")
  write.table(rivi, loki, sep = ",", row.names = FALSE,
              col.names = !file.exists(loki), append = file.exists(loki))
  invisible(NULL)
}

ruudukko <- expand.grid(kieli = KIELET, ehto = EHDOT, ajo = seq_len(N_AJOT),
                        stringsAsFactors = FALSE)
for (i in seq_len(nrow(ruudukko))) {
  aja_yksi(ruudukko$kieli[i], ruudukko$ehto[i], ruudukko$ajo[i])
}

if (TOISTOTESTI) {
  aja_yksi(KIELET[1], EHDOT[1], 1, id_lisa = "_toisto")
  a <- file.path(KANSIO, sprintf("vastaus_%s_%s_ajo1.txt", KIELET[1], EHDOT[1]))
  b <- file.path(KANSIO, sprintf("vastaus_%s_%s_ajo1_toisto.txt", KIELET[1], EHDOT[1]))
  if (file.exists(a) && file.exists(b)) {
    sama <- identical(lue(a), lue(b))
    kirjoita(paste("Sama siemen, malli ja lampotila -> identtinen teksti:", sama),
             file.path(KANSIO, "toistotesti.txt"))
    message("Toistotesti: identtinen = ", sama)
  }
}

# Ajoymparisto talteen (mallin versio, R-paketit)
kirjoita(c(tryCatch(system2("ollama", "list", stdout = TRUE), error = function(e) "ollama list ei onnistunut"),
           "", capture.output(sessionInfo())),
         file.path(KANSIO, "istunto.txt"))

# --- 5. Mittarit ------------------------------------------------------------------
johd <- johdetut_luvut(yhteenveto)
tiedostot <- list.files(KANSIO, pattern = "^vastaus_.*\\.txt$")

tulos <- lapply(tiedostot, function(f) {
  id <- sub("^vastaus_(.*)\\.txt$", "\\1", f)
  vastaus   <- lue(file.path(KANSIO, f))
  konteksti <- lue(file.path(KANSIO, paste0("konteksti_", id, ".txt")))
  v <- luokittele_luvut(vastaus, lahdeteksti, johd, konteksti)
  if (nrow(v) > 0) {
    v$id <- id
    v$ymparisto <- vapply(v$token, function(t) {
      p <- regexpr(t, vastaus, fixed = TRUE)
      substr(vastaus, max(1, p - 40), p + nchar(t) + 40)
    }, character(1))
  }
  m <- data.frame(
    id = id,
    kieli = sub("^(fi|en)_.*", "\\1", id),
    ehto  = ifelse(grepl("_ei_rag_", id), "ei_rag", "rag"),
    ajo   = as.integer(sub(".*_ajo(\\d+).*", "\\1", id)),
    toisto = grepl("_toisto$", id),
    sanoja = length(strsplit(vastaus, "\\s+")[[1]]),
    lukuja = nrow(v),
    yhteenveto = sum(v$luokka == "yhteenveto"),
    johdettu   = sum(v$luokka == "johdettu"),
    konteksti  = sum(v$luokka == "konteksti"),
    tukematon  = sum(v$luokka == "tukematon")
  )
  m$osuus_tukematon <- if (m$lukuja > 0) m$tukematon / m$lukuja else NA
  list(m = m, v = v)
})

mittarit <- do.call(rbind, lapply(tulos, `[[`, "m"))
luvut    <- do.call(rbind, Filter(function(x) nrow(x) > 0, lapply(tulos, `[[`, "v")))
write.csv(mittarit, file.path(KANSIO, "mittarit_ajoittain.csv"), row.names = FALSE)
write.csv(luvut[luvut$luokka == "tukematon", ],
          file.path(KANSIO, "luvut_tarkistus.csv"), row.names = FALSE)

pm <- mittarit[!mittarit$toisto, ]
ehdoittain <- aggregate(cbind(lukuja, yhteenveto, johdettu, konteksti, tukematon) ~ kieli + ehto,
                        data = pm, FUN = sum)
ehdoittain$osuus_tukematon <- round(ehdoittain$tukematon / ehdoittain$lukuja, 3)
write.csv(ehdoittain, file.path(KANSIO, "mittarit_ehdoittain.csv"), row.names = FALSE)
print(ehdoittain)

# --- 6. Ihmisarviointilomake -------------------------------------------------
kappaleet <- lapply(pm$id, function(id) {
  t <- lue(file.path(KANSIO, paste0("vastaus_", id, ".txt")))
  k <- trimws(strsplit(t, "\n\\s*\n")[[1]])
  k <- k[nzchar(k)]
  data.frame(id = id, kappale = seq_along(k), teksti = k,
             tarkkuus_1_5 = NA, terminologia_1_5 = NA,
             hyodyllisyys_1_5 = NA, kommentti = "", stringsAsFactors = FALSE)
})
lomake <- do.call(rbind, kappaleet)
# Sokkoutus: arvioija ei nae ehtoa; avain tallennetaan erilleen
lomake$arviointi_id <- sample(seq_len(nrow(lomake)))
write.csv(lomake[order(lomake$arviointi_id), c("arviointi_id", "teksti", "tarkkuus_1_5",
                                               "terminologia_1_5", "hyodyllisyys_1_5", "kommentti")],
          file.path(KANSIO, "arviointilomake.csv"), row.names = FALSE)
write.csv(lomake[, c("arviointi_id", "id", "kappale")],
          file.path(KANSIO, "arviointiavain_ALA_NAYTA_ARVIOIJILLE.csv"), row.names = FALSE)
message("Valmis. Tulokset kansiossa ", KANSIO)
