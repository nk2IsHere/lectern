return {
  { title = "Two Towns", act = 2, point = 8, choices = {
    { ways = {
      { title = "Boom Town", when = { "env_magnusCourtyard#98fda83761cb1795" }, point = 8, choices = {
        "env_magnusCourtyard#fcda07270c4361d8",
        "env_magnusCourtyard#e07faf69cdf95665",
        "env_magnusCourtyard#9b193405049289a1",
      } },
      { title = "Redstonia", when = { "env_ellieCourtyard#222a203aba8c7df6" }, point = 12, choices = {
        "env_ellieCourtyard#ec096b0fb9e33c82",
        "env_ellieCourtyard#567f312d8e6e501f",
        { id = "env_ellieCourtyard#f93321f6fd6904a5", labels = { "Leave it" }, question = "A spare repeater" },
        "env_ellieCourtyard#4872d3d1b68cd815",
        "env_ellieCourtyard#3288a8b5ae0eaa52",
        "env_ellieCourtyard#1d83cecc9ea6e3d6",
        "env_ellieCourtyard#d4e2b7f50b1a944b",
      } },
    } },
  } },
  { title = "Two Legends", act = 2, point = 10, choices = {
    { ways = {
      { title = "Magnus's arena", when = { "env_magnusInterior#4c85a1df7034ed2f" }, point = 10, choices = {
        "env_magnusInterior#48f626e96359221a",
        "env_magnusInterior#7276369baf256268",
        "env_magnusInterior#e93f69b0643aef71",
        "env_magnusInterior#5568dae15b405a95",
      } },
      { title = "Ellegaard's workshop", when = { "env_ellieInterior#a38d63c2757f410d" }, point = 13, choices = {
        "env_ellieInterior#96835f784b393a61",
        { id = "env_ellieInterior#4bb8955d1f95f734", labels = { "Look at it", "Press it" }, question = "The button with a bat" },
        "env_ellieInterior#97c8fa5b78c2ac3c",
        "env_ellieInterior#c37eb3c5c3e59160",
        "env_ellieInterior#aa298862bd7edd9e",
        "env_ellieInterior#b8cc4e107f1ebca0",
      } },
    } },
  } },
  { title = "Reunion", act = 3, point = 18, choices = {
    { ways = {
      { title = "Gabriel is back", when = { "env_templeHub#7ea50fb278650f54" }, choices = {
        "env_templeHub#4124d3ca1c7a3a38",
      } },
      { title = "Petra is back", when = { "env_templeHub#e584c74084839229" }, choices = {
        "env_templeHub#21b1e1ed15f7916e",
      } },
    } },
    { ways = {
      { title = "You brought Magnus", when = { "env_templeHub#8a522f6a1540c81a" }, choices = {
        "env_templeHub#6a8f6b20b69ea8f9",
        "env_templeHub#1e49b1f3e8133560",
      } },
      { title = "You brought Ellegaard", when = { "env_templeHub#d540bc5c1249bc02" }, choices = {
        "env_templeHub#65d70fb761ac69d1",
        "env_templeHub#c0619b741343b4fe",
      } },
    } },
    "env_templeHub#dd43671b31f39caf",
    "env_templeHub#e02c15706e304ec0",
  } },
  { title = "To the Fortress", act = 3, point = 20, choices = {
    { ways = {
      { title = "At night, with Magnus", when = { "env_forestTile#3c3a4f0bd356667d" }, choices = {
        "env_forestTile#ccedef3859b24639",
        "env_forestTile#1b2fcca1186dd34d",
      } },
      { title = "At night, with Ellegaard", when = { "env_forestTile#72d7d22438b2fe6c" }, choices = {
        "env_forestTile#2b552eee5e8df149",
        "env_forestTile#e71d80a7d56f5213",
      } },
      { title = "By day, with Magnus", when = { "env_templeHub#59d6ad7bfa4ba160" }, choices = {
        "env_templeHub#28ced8efadb269a9",
      } },
      { title = "By day, with Ellegaard", when = { "env_templeHub#d9a772ba1bab1cfd" }, choices = {
        "env_templeHub#790905941d3efc57",
      } },
    } },
  } },
  { title = "Soren's Fortress", act = 3, point = 21, choices = {
    { ways = {
      { title = "You fell into the maze", when = { "env_sorenCourtyard#1e1915d8569bf9c5" }, choices = {
        "env_sorenCourtyard#de023a5d591bdfeb",
      } },
      { title = "You kept your footing", when = { "env_sorenCourtyard#43ed130c58bd6525" }, choices = {} },
    } },
  } },
  { title = "Soren's Library", act = 3, point = 23, choices = {
    { ways = {
      { title = "Gabriel's secret", when = { "env_sorenInterior#a139012d8abad2d3" }, choices = {
        "env_sorenInterior#87c6853d6c382210",
      } },
      { title = "Petra's secret", when = { "env_sorenInterior#9ffae1a511740a93" }, choices = {
        "env_sorenInterior#7672963096d9271a",
      } },
    } },
    "env_sorenInterior#f093ea2234228c4f",
  } },
}
