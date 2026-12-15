# Lisämittari: kuinka paljon generoitu teksti toistaa haettua (ESS-) dokumentaatiota?
#
# Aja vasta kun arviointi_ESS11.R on valmis. Ei kutsu mallia eikä muuta
# mitään tulostiedostoja; lukee vain kansion tulokset_ESS11 tiedostot ja
# kirjoittaa kaksi uutta CSV-tiedostoa.
#
# Mittari: otetaan vastauksen sanajonot (n-grammit, oletus 4 sanaa), jotka
# EIVÄT esiinny kehotteessa ilman hakukontekstia (eli ovat "uutta tekstiä").
# Näistä lasketaan osuus, joka löytyy haetusta kontekstista. Haettu konteksti
# otetaan samasta kielestä ja ajosta RAG-ajon tiedostosta, joten ei-RAG-ajo
# antaa vertailutason (sattumalta samaan muotoon päätyvät sanajonot).

KANSIO <- "tulokset_ESS11"
N      <- 4

sanat <- function(x) {
  x <- tolower(paste(x, collapse = " "))
  x <- gsub("[^\\p{L}\\p{N}]+", " ", x, perl = TRUE)
  s <- strsplit(trimws(x), " +")[[1]]
  s[nzchar(s)]
}
ngrammit <- function(s, n = N) {
  if (length(s) < n) return(character(0))
  unique(vapply(seq_len(length(s) - n + 1),
                function(i) paste(s[i:(i + n - 1)], collapse = " "), ""))
}
lue <- function(polku) {
  if (!file.exists(polku)) return(NULL)
  readLines(polku, warn = FALSE, encoding = "UTF-8")
}

tiedostot <- list.files(KANSIO, pattern = "^vastaus_(fi|en)_(ei_rag|rag)_ajo[0-9]+\\.txt$")
rivit <- lapply(tiedostot, function(f) {
  m <- regmatches(f, regexec("^vastaus_(fi|en)_(ei_rag|rag)_ajo([0-9]+)\\.txt$", f))[[1]]
  kieli <- m[2]; ehto <- m[3]; ajo <- m[4]
  vastaus   <- lue(file.path(KANSIO, f))
  konteksti <- lue(file.path(KANSIO, sprintf("konteksti_%s_rag_ajo%s.txt", kieli, ajo)))
  ilman     <- lue(file.path(KANSIO, sprintf("kehote_%s_ei_rag_ajo%s.txt", kieli, ajo)))
  if (is.null(vastaus) || is.null(konteksti) || is.null(ilman)) return(NULL)
  g_vast <- ngrammit(sanat(vastaus))
  uudet  <- setdiff(g_vast, ngrammit(sanat(ilman)))
  osuus  <- if (length(uudet) == 0) NA_real_ else mean(uudet %in% ngrammit(sanat(konteksti)))
  data.frame(id = sub("^vastaus_|\\.txt$", "", f), kieli = kieli, ehto = ehto,
             ajo = as.integer(ajo), uusia_ngrammeja = length(uudet),
             osuus_kontekstista = osuus)
})
tulos <- do.call(rbind, Filter(Negate(is.null), rivit))
if (is.null(tulos)) stop("Ei löytynyt vastaus-/konteksti-/kehotetiedostoja kansiosta ", KANSIO)

write.csv(tulos, file.path(KANSIO, "lisamittari_sanamuoto_ajoittain.csv"), row.names = FALSE)
yhteenveto <- aggregate(osuus_kontekstista ~ kieli + ehto, tulos,
                        function(x) c(keskiarvo = mean(x, na.rm = TRUE), n = sum(!is.na(x))))
yhteenveto <- do.call(data.frame, yhteenveto)
write.csv(yhteenveto, file.path(KANSIO, "lisamittari_sanamuoto_ehdoittain.csv"), row.names = FALSE)
print(yhteenveto)
