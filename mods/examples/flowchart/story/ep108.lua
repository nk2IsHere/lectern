return {
  { title = "The Long Stairs", act = 1, point = 3, choices = {
    "env_portalHallway108#9d309e74c0a83184",
    "env_portalHallway108#352c89aeb935e44b",
  } },
  { title = "Spleef", act = 1, point = 4, choices = {
    { ways = {
      { title = "Reach for Petra", when = { "env_arenaSpleef#0bf7a72d3c19ed79" }, choices = {} },
      { title = "Reach for Ivor", when = { "env_arenaSpleef#defb25bf6e14eb7d" }, choices = {} },
    } },
    "env_arenaSpleef#1ee13266de58e93d",
    "env_arenaSpleef#584488555a938203",
    "env_arenaSpleef#0b8ed23dbd486e56",
    "env_arenaSpleef#a24f538cbb4fd75c",
  } },
  { title = "The Village", act = 1, point = 6, choices = {
    "env_snowyVillage#d21702dbf91facc8",
    "env_snowyVillage#cffad0df3622c580",
    { ways = {
      { title = "Petra thanks you", when = { "env_arenaSpleef#0bf7a72d3c19ed79" }, choices = {
        "env_snowyVillage#b727d86d59b1356a",
      } },
      { title = "Ivor thanks you", when = { "env_arenaSpleef#defb25bf6e14eb7d" }, choices = {
        "env_snowyVillage#612ae21587cb3ddb",
      } },
    } },
  } },
  { title = "The Lava Race", act = 2, point = 10, choices = {
    { ways = {
      { title = "You snubbed Hadrian", when = { "env_arenaLavaRace#bf2fdb233a3b62dd" }, choices = {
        "env_arenaLavaRace#214435c0de56caaa",
      } },
      { title = "You played along", when = { "env_arenaLavaRace#09600a64602581df" }, choices = {
        "env_arenaLavaRace#a17d41728f63e77e",
      } },
    } },
    "env_arenaLavaRace#89b3812a9e6da22e",
  } },
  { title = "After the Race", act = 2, point = 14, choices = {
    "env_snowyVillagePond#4d252c6c826b63c4",
    "env_snowyVillagePond#f60628684085e9ea",
  } },
  { title = "Hadrian's Offer", act = 2, point = 15, choices = {
    "env_snowyVillagePalace#8aba15dac3743340",
    "env_snowyVillagePalace#e7941a79964f4483",
    "env_snowyVillagePalace#5a9858deb3250717",
    "env_snowyVillagePalace#435818c100b3133c",
  } },
  { title = "The Rally", act = 3, point = 19, choices = {
    { ways = {
      { title = "You took the deal", when = { "env_snowyVillageNight#adb242ac2b4a86ae" }, choices = {
        "env_snowyVillageNight#121f37e6539d6074",
      } },
      { title = "You refused the deal", when = { "env_snowyVillageNight#08abed719c8e7e62" }, choices = {
        "env_snowyVillageNight#29e19b94215588a1",
      } },
    } },
    "env_snowyVillageNight#b81402457ae9d9ef",
    "env_snowyVillageNight#83ef04e8aa740fa9",
    { ways = {
      { title = "Tell them the truth", after = { "env_snowyVillageNight#83ef04e8aa740fa9", 1 }, choices = {
        "env_snowyVillageNight#5cb723c4181c7b41",
        "env_snowyVillageNight#09286458ea955a6b",
      } },
      { title = "Keep the legend alive", after = { "env_snowyVillageNight#83ef04e8aa740fa9", 2 }, choices = {
        "env_snowyVillageNight#116b1c67ae1a356d",
      } },
    } },
    "env_snowyVillageNight#ac50b39d1f1162b1",
  } },
  { title = "Walls", act = 3, point = 20, choices = {
    "env_arenaWalls#d6fd2449034a3bb4",
    "env_arenaWalls#a815d7e8a85af6b7",
  } },
  { title = "Goodbyes", act = 3, point = 23, choices = {
    "env_portalHallway108_return#5b39bb93c59a7ffb",
    { ways = {
      { title = "Harper returns to town", when = { "env_portalHallway108_return#3a2d53cf8a61d7af" }, choices = {
        "env_portalHallway108_return#ce98776fd891ac15",
      } },
      { title = "Harper has no home", when = { "env_portalHallway108_return#3c0a301e8932c21c" }, choices = {
        "env_portalHallway108_return#95f4539e2aa6b65f",
      } },
      { title = "Leave Harper alone", when = { "env_portalHallway108_return#b70949ab7875bcd1" }, choices = {} },
    } },
  } },
}
