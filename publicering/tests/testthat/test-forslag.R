arter <- c("Gråsej", "Svart smörbult", "Torsk", "Berggylta")

test_that("forslag_ur_filnamn tolkar art, livsstadium, område och år", {
  expect_equal(forslag_ur_filnamn("Grasej_vuxen_vastkusten_2025.tif", arter)[c("art", "livsstadium", "omrade", "ar", "titel", "id")],
               list(art = "Gråsej", livsstadium = "Vuxen", omrade = "västkusten", ar = 2025L,
                    titel = "Gråsej vuxen västkusten", id = "grasej-vuxen-vastkusten-2025"))
  expect_equal(forslag_ur_filnamn("Svart smörbult_uppväxt_västkust_2021.tif", arter)$art, "Svart smörbult")
  f <- forslag_ur_filnamn("Blavitling_vuxen_vastkusten_2025.tif", arter)
  expect_equal(f$art, "Blavitling"); expect_false(f$art_kand)
  expect_null(forslag_ur_filnamn("karta.tif", arter)$livsstadium)
})

test_that("para_kontinuerlig hittar filer med samma namn på annan sökväg", {
  alla <- c("data/data/rst/NMK Ryssja/Berggylta_uppväxt_västkust_2021.tif",
            "data/rst/NMK Ryssja/Berggylta_uppväxt_västkust_2021.tif",
            "data/rst/NMK Trål/r/proj_Marulk.tif", "data/data/rst/NMK Trål/proj_Marulk.tif")
  expect_equal(para_kontinuerlig(alla[1], alla, upptagna = alla[c(1, 4)]), alla[2])
  expect_equal(para_kontinuerlig(alla[4], alla, upptagna = alla[c(1, 4)]), alla[3])
})

test_that("para_kontinuerlig parar inte en fil med sig själv när den finns både relativt och som hel sökväg", {
  rot <- normalizePath(withr::local_tempdir(), winslash = "/")
  dir.create(file.path(rot, "annan"))
  file.create(file.path(rot, c("abborre.tif", "annan/abborre.tif")))
  vald <- file.path(rot, "abborre.tif")
  alla <- c("abborre.tif", "annan/abborre.tif", vald)
  expect_equal(para_kontinuerlig(vald, alla, upptagna = vald, filrot = rot), "annan/abborre.tif")
  expect_equal(para_kontinuerlig(vald, c("abborre.tif", vald), upptagna = vald, filrot = rot), character(0))
})

test_that("para_kontinuerlig parar binary med wmean i samma mapp, också bland filerna i samma omgång", {
  rot <- normalizePath(withr::local_tempdir(), winslash = "/")
  namn <- c("abborre_ensemble_binary_d0-6m.tif", "abborre_ensemble_wmean_d0-6m.tif",
            "gadda_ensemble_binary_d0-6m.tif", "gadda_ensemble_wmean_d0-6m.tif")
  file.create(file.path(rot, namn))
  valda <- file.path(rot, namn)
  alla <- c(namn, valda)
  expect_equal(para_kontinuerlig(valda[1], alla, upptagna = valda, filrot = rot, fria = valda), valda[2])
  expect_equal(para_kontinuerlig(valda[3], alla, upptagna = valda, filrot = rot, fria = valda), valda[4])
  # wmean är ingen klassad fil och får ingen kontinuerlig motsvarighet på rollordet.
  expect_equal(para_kontinuerlig(valda[2], alla, upptagna = valda, filrot = rot, fria = valda), character(0))
  # Utan fria är en upptagen wmean-fil inget förslag; utan filrot och bara relativa namn hittas den.
  expect_equal(para_kontinuerlig(valda[1], alla, upptagna = valda, filrot = rot), character(0))
  expect_equal(para_kontinuerlig(namn[1], namn), namn[2])
})
