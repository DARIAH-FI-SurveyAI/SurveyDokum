# Roolintunnistuksen uusinta (ei kielimallia, kestää sekunteja).
# Vertaa sd_detect_roles()-tulosta ESS11_muuttujat.csv:n odotettuihin rooleihin
# parannetulla R/roles.R-versiolla. Aja RStudiossa, työhakemisto PAPERI,
# ja käynnistä R uudelleen ennen ajoa.
devtools::load_all("path/to/SurveyDokum")   # MUOKKAA: paketin polku

muuttujat <- read.csv("ESS11_muuttujat.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
load("ESS11_FI.Rda")                                   # -> ESS11_FI (haven-labelled)

# A) Kuten alkuperäisessä arvioinnissa: labelit nollataan new_sd_data():n jälkeen
aineisto <- SurveyDokum:::new_sd_data(ESS11_FI[muuttujat$muuttuja])
aineisto$data <- haven::zap_labels(haven::zap_label(aineisto$data))
a <- SurveyDokum:::sd_detect_roles(aineisto)

# B) Ilman zap_labels()-kiertotietä (haven_labelled-sarakkeet sellaisenaan)
b <- SurveyDokum:::sd_detect_roles(SurveyDokum:::new_sd_data(ESS11_FI[muuttujat$muuttuja]))

vertaa <- function(x) {
  r <- data.frame(muuttuja = muuttujat$muuttuja, odotettu = muuttujat$odotettu_rooli,
                  havaittu = unname(unlist(x$meta$roles)[muuttujat$muuttuja]),
                  stringsAsFactors = FALSE)
  r$oikein <- r$odotettu == r$havaittu
  r
}
ra <- vertaa(a); rb <- vertaa(b)
cat("\nA) labelit nollattu:      ", sum(ra$oikein), "/", nrow(ra), "\n")
cat("B) labelit mukana (uusi): ", sum(rb$oikein), "/", nrow(rb), "\n")
cat("A ja B samat roolit:      ", identical(ra$havaittu, rb$havaittu), "\n\n")
cat("Väärin (A):\n"); print(ra[!ra$oikein, ])
cat("\nVäärin (B):\n"); print(rb[!rb$oikein, ])

dir.create("tulokset_ESS11", showWarnings = FALSE)
write.csv(ra, "tulokset_ESS11/roolivertailu_uusi.csv", row.names = FALSE)
