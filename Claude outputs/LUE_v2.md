# Hakupilotti v2: mitä on uutta ja miten ajetaan

## Tiedostot (kansioon `prototyyppi/hakuarviointi/`)
- `arviointikyselyt_v2.yaml`: 44 kyselyä
  - 12 käsitetason kyselyä, joiden oikea vastaus on koko mittari (esim. institutionaalinen luottamus = 7 kysymystä)
  - 6 monitulkintaista kyselyä ("luottamus", "health", "koulutus" …)
  - 8 ruotsinkielistä kyselyä (pankissa ei ole ruotsia, joten nämä testaavat haun kielestä toiseen)
  - 8 arkikielistä kyselyä
  - 10 negatiivista kyselyä, joista osa on tarkoituksella lähellä pankin aiheita (luottamus somealustoihin, koronarokotukset, tekoäly työssä)
- `hakuarviointi_v2.R`: ajoskripti. v1-skripti ja v1-tulokset jäävät ennalleen.

## Uutta skriptissä
- Jokaisen osuman **samankaltaisuuspiste** tallennetaan (`piste1`, `top5_pisteet`).
- **Kattavuus@5** käsitetason kyselyille kertoo, kuinka suuri osa mittarin kysymyksistä on viiden ensimmäisen joukossa.
- **Kynnysanalyysi** (`kynnys.csv`) kertoo, erottuvatko "pankissa ei ole tätä" -kyselyt oikeista osumista ensimmäisen osuman pisteen perusteella. Tulos annetaan AUC-lukuna ja parhaana kynnysarvona.
- Mukana ei ole enää yhdistelmähakua eikä nomic-embed-text-mallia, koska v1:n perusteella ne olivat heikkoja.
- Skripti tarkistaa alussa, että kaikki oikeiksi vastauksiksi merkityt muuttujat löytyvät pankista.

## Ajo
```r
setwd("C:/Users/maria/SurveyDesign")
source("prototyyppi/hakuarviointi/hakuarviointi_v2.R")
```
Tulokset tallentuvat kansioon `prototyyppi/hakuarviointi/tulokset_v2/`.

## Ajamatta
Skriptiä ei ole ajettu. Pisteiden suunta (ragnarin `metric_value` on joko etäisyys tai samankaltaisuus) tarkistetaan ajon aikana automaattisesti. Jos suunta on toinen kuin oletettiin, konsoliin tulee siitä ilmoitus.
