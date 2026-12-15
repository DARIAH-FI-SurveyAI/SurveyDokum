# =============================================================================
# Hakupilotti v2: vaikeampi arviointiaineisto + samankaltaisuuspisteet + kynnysanalyysi
#
# Erot v1:een (hakuarviointi.R):
#   - arviointiaineisto arviointikyselyt_v2.yaml (käsitetaso, monitulkintaiset, ruotsi,
#     arkikieliset, 10 negatiivista)
#   - jokaisen osuman samankaltaisuuspiste talteen (vss: 1 - kosinietäisyys)
#   - kattavuus@5 käsitetason kyselyille (osuus mittarin kysymyksistä viiden ensimmäisen joukossa)
#   - kynnysanalyysi: millä 1. osuman samankaltaisuuden rajalla "ei sopivaa kysymystä"
#     erottuu oikeista osumista
#   - ei hybridiä (heikensi v1:ssä), nomic-embed-text pois (ei toimi suomella)
#
# Ajo: työhakemisto C:/Users/maria/SurveyDesign, sitten
#      source("prototyyppi/hakuarviointi/hakuarviointi_v2.R")
# =============================================================================

library(ragnar)

POLKU_PANKKI   <- "kysymyspankki/ESS11_pankki.yaml"
POLKU_KYSELYT  <- "prototyyppi/hakuarviointi/arviointikyselyt_v2.yaml"
POLKU_TULOKSET <- "prototyyppi/hakuarviointi/tulokset_v2"
TOP_N <- 20

MALLIT <- list(
  list(malli = "bge-m3", doc_prefix = "", query_prefix = ""),
  list(malli = "qwen3-embedding:0.6b", doc_prefix = "",
       query_prefix = "Instruct: Given a description of what a survey should measure, retrieve matching survey questions\nQuery: "),
  list(malli = "embeddinggemma", doc_prefix = "", query_prefix = "")
)
VARIANTIT <- list(en = "en", en_fi = c("en", "fi"))

dir.create(POLKU_TULOKSET, showWarnings = FALSE, recursive = TRUE)

# --- 1. Aineisto --------------------------------------------------------------

pankki  <- yaml::read_yaml(POLKU_PANKKI)$items
kyselyt <- yaml::read_yaml(POLKU_KYSELYT)$kyselyt

# Tarkistus: kaikki gold-muuttujat löytyvät pankista
pankin_nimet <- vapply(pankki, \(it) it$variable$name, character(1))
puuttuvat <- setdiff(unlist(lapply(kyselyt, \(k) unlist(k$gold))), pankin_nimet)
if (length(puuttuvat)) stop("Gold-muuttujia puuttuu pankista: ", paste(puuttuvat, collapse = ", "))

hakuteksti <- function(it, kielet) {
  osat <- c(
    paste("Muuttuja:", it$variable$name, "-", it$variable$label),
    if (!is.null(it$module)) paste("Moduuli:", it$module),
    if ("en" %in% kielet) it$text$en,
    if ("fi" %in% kielet) it$text$fi
  )
  paste(osat, collapse = "\n")
}

chunkit <- function(kielet) {
  data.frame(
    item_id = pankin_nimet,
    text    = vapply(pankki, \(it) hakuteksti(it, kielet), character(1)),
    stringsAsFactors = FALSE
  )
}

# --- 2. Storet (kuten v1) -----------------------------------------------------

tee_embed <- function(malli, prefix) {
  eval(bquote(function(x) ragnar::embed_ollama(paste0(.(prefix), x), model = .(malli))))
}

tee_store <- function(chunks, embed) {
  luo <- function(embed) ragnar_store_create(
    location = ":memory:", embed = embed,
    extra_cols = data.frame(item_id = character()), version = 1
  )
  st <- if (is.null(embed)) {
    tryCatch(luo(NULL), error = function(e) luo(function(x) matrix(1, nrow = length(x), ncol = 2)))
  } else luo(embed)
  ragnar_store_insert(st, chunks)
  ragnar_store_build_index(st)
  st
}

malli_saatavilla <- function(malli) {
  ok <- tryCatch({ ragnar::embed_ollama("testi", model = malli); TRUE }, error = function(e) FALSE)
  if (!ok) message("Ohitetaan ", malli, " (ei saatavilla: aja `ollama pull ", malli, "`)")
  ok
}

# --- 3. Haku: tunnisteet + pisteet --------------------------------------------

# Palauttaa data.framen (item_id, piste), paras ensin. Piste: suurempi = parempi.
#   vss:  1 - kosinietäisyys (eli kosinisamankaltaisuus)
#   bm25: BM25-pistemäärä sellaisenaan (ei vertailukelpoinen vss-pisteiden kanssa)
hae <- function(store, kysely, menetelma, chunks, qvec = NULL) {
  res <- switch(menetelma,
    bm25 = ragnar_retrieve_bm25(store, kysely, top_k = TOP_N),
    vss  = ragnar_retrieve_vss(store, kysely, top_k = TOP_N, query_vector = qvec)
  )
  ids <- if (!is.null(res$item_id)) res$item_id else chunks$item_id[match(res$text, chunks$text)]
  arvo <- if (!is.null(res$metric_value)) as.numeric(res$metric_value) else rep(NA_real_, nrow(res))
  nimi <- if (!is.null(res$metric_name)) as.character(res$metric_name[1]) else ""
  piste <- if (menetelma == "vss") {
    if (grepl("inner", nimi)) -arvo else 1 - arvo   # oletus: kosinietäisyys
  } else arvo
  # Järjestys otetaan ragnarilta sellaisenaan (paras ensin). Jos pisteet kasvavat listan
  # loppua kohti, metric_value olikin jo samankaltaisuus -> käännetään takaisin.
  n_ok <- sum(!is.na(piste))
  if (menetelma == "vss" && n_ok > 1 && piste[1] < piste[n_ok]) {
    if (!isTRUE(getOption("hakuarviointi.varoitettu"))) {
      message("  Huom: metric_value näyttää olevan samankaltaisuus eikä etäisyys; käytetään sellaisenaan.")
      options(hakuarviointi.varoitettu = TRUE)
    }
    piste <- 1 - piste
  }
  d <- data.frame(item_id = ids, piste = piste, stringsAsFactors = FALSE)
  d[!duplicated(d$item_id), ]
}

tulos_rivi <- function(k, malli, variantti, menetelma, d) {
  ids  <- d$item_id
  gold <- unlist(k$gold)
  n_g  <- length(gold)
  sija <- if (n_g) { s <- which(ids %in% gold); if (length(s)) s[1] else NA_integer_ } else NA_integer_
  osumia5 <- if (n_g) sum(head(ids, 5) %in% gold) else NA_integer_
  data.frame(
    malli = malli, variantti = variantti, menetelma = menetelma,
    id = k$id, kieli = k$kieli, tyyppi = k$tyyppi, kysely = k$kysely,
    gold = paste(gold, collapse = ";"), n_gold = n_g,
    sija = sija,
    osumia5 = osumia5,
    kattavuus5 = if (n_g) osumia5 / min(n_g, 5) else NA_real_,
    piste1 = d$piste[1],                                         # paras piste
    piste_gold = if (!is.na(sija)) d$piste[sija] else NA_real_,  # ensimmäisen oikean piste
    top5 = paste(head(ids, 5), collapse = ";"),
    top5_pisteet = paste(round(head(d$piste, 5), 3), collapse = ";"),
    stringsAsFactors = FALSE
  )
}

tulokset <- list()
for (vn in names(VARIANTIT)) {
  ch <- chunkit(VARIANTIT[[vn]])

  message("BM25, variantti ", vn)
  st_bm25 <- tee_store(ch, embed = NULL)
  for (k in kyselyt) {
    tulokset[[length(tulokset) + 1]] <- tulos_rivi(k, "-", vn, "bm25", hae(st_bm25, k$kysely, "bm25", ch))
  }

  for (m in MALLIT) {
    if (!malli_saatavilla(m$malli)) next
    message("Upotusmalli ", m$malli, ", variantti ", vn)
    t0 <- Sys.time()
    st <- tee_store(ch, embed = tee_embed(m$malli, m$doc_prefix))
    for (k in kyselyt) {
      qvec <- ragnar::embed_ollama(paste0(m$query_prefix, k$kysely), model = m$malli)
      tulokset[[length(tulokset) + 1]] <- tulos_rivi(k, m$malli, vn, "vss", hae(st, k$kysely, "vss", ch, qvec))
    }
    message("  valmis ", round(difftime(Sys.time(), t0, units = "secs")), " s")
  }
}
tulokset <- do.call(rbind, tulokset)

# --- 4. Yhteenveto: osumat tyypeittäin ----------------------------------------

pos <- tulokset[tulokset$tyyppi != "negatiivinen", ]
pos$osuma1 <- as.numeric(!is.na(pos$sija) & pos$sija <= 1)
pos$osuma5 <- as.numeric(!is.na(pos$sija) & pos$sija <= 5)

yht_tyyppi <- aggregate(cbind(osuma1, osuma5, kattavuus5) ~ malli + variantti + menetelma + tyyppi,
                        data = pos, FUN = mean)
yht_kieli  <- aggregate(cbind(osuma1, osuma5) ~ malli + variantti + menetelma + kieli,
                        data = pos, FUN = mean)
yht_kaikki <- aggregate(cbind(osuma1, osuma5) ~ malli + variantti + menetelma, data = pos, FUN = mean)
yht_kaikki <- yht_kaikki[order(-yht_kaikki$osuma5, -yht_kaikki$osuma1), ]

# --- 5. Kynnysanalyysi: erottuuko "ei sopivaa kysymystä"? ---------------------
#
# Työkalu näyttäisi ehdokkaat vain, jos 1. osuman samankaltaisuus >= kynnys.
# Positiiviset = kyselyt, joilla on oikea vastaus ja 1. osuma on oikea (halutaan näyttää).
# Negatiiviset = kyselyt, joille pankissa ei ole kysymystä (halutaan hylätä).
# AUC = todennäköisyys, että satunnainen positiivinen saa korkeamman pisteen kuin
#       satunnainen negatiivinen (0.5 = ei erottelua, 1 = täydellinen).

kynnys_rivit <- list()
vss <- tulokset[tulokset$menetelma == "vss", ]
for (avain in unique(paste(vss$malli, vss$variantti, sep = "|"))) {
  d <- vss[paste(vss$malli, vss$variantti, sep = "|") == avain, ]
  p <- d$piste1[d$tyyppi != "negatiivinen" & !is.na(d$sija) & d$sija == 1]
  n <- d$piste1[d$tyyppi == "negatiivinen"]
  if (!length(p) || !length(n)) next
  auc <- mean(outer(p, n, ">") + 0.5 * outer(p, n, "=="))
  ehdokkaat <- sort(unique(c(p, n)))
  tasap <- vapply(ehdokkaat, \(t) (mean(p >= t) + mean(n < t)) / 2, numeric(1))
  t_paras <- ehdokkaat[which.max(tasap)]
  kynnys_rivit[[length(kynnys_rivit) + 1]] <- data.frame(
    malli = d$malli[1], variantti = d$variantti[1],
    pos_n = length(p), neg_n = length(n),
    pos_min = min(p), pos_mediaani = median(p),
    neg_mediaani = median(n), neg_max = max(n),
    auc = auc, kynnys = t_paras,
    pos_sailyy = mean(p >= t_paras), neg_hylataan = mean(n < t_paras)
  )
}
kynnys <- do.call(rbind, kynnys_rivit)

# --- 6. Tallennus ja tulostus -------------------------------------------------

kirjoita <- function(x, nimi) write.csv(x, file.path(POLKU_TULOKSET, nimi), row.names = FALSE, fileEncoding = "UTF-8")
kirjoita(tulokset,   "kyselykohtaiset.csv")
kirjoita(yht_kaikki, "yhteenveto.csv")
kirjoita(yht_tyyppi, "yhteenveto_tyyppi.csv")
kirjoita(yht_kieli,  "yhteenveto_kieli.csv")
kirjoita(kynnys,     "kynnys.csv")

pyor <- function(d) { i <- vapply(d, is.numeric, logical(1)); d[i] <- lapply(d[i], round, 2); d }
cat("\n== Kaikki positiiviset (n =", length(unique(pos$id)), ") ==\n");  print(pyor(yht_kaikki), row.names = FALSE)
cat("\n== Tyypeittäin (vss) ==\n"); print(pyor(yht_tyyppi[yht_tyyppi$menetelma == "vss", ]), row.names = FALSE)
cat("\n== Kielittäin (vss) ==\n");  print(pyor(yht_kieli[yht_kieli$menetelma == "vss", ]), row.names = FALSE)
cat("\n== Kynnysanalyysi ==\n");    print(pyor(kynnys), row.names = FALSE)
cat("\nTulokset tallennettu:", POLKU_TULOKSET, "\n")
