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
