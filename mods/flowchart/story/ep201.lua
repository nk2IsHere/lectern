return {
  { title = "Treasure Room", act = 1, point = 3, choices = {
    "env_orderHallTreasureRoom_intro#c436d06c48a41671",
  } },
  { title = "Beacontown", act = 1, point = 4, choices = {
    "env_beaconTown#d3cac8a68b52d4cc",
    { ways = {
      { title = "A tower of wool", when = { "env_beaconTown#81b4f09b4a89dd0e" }, choices = {} },
      { title = "A tower of wood", when = { "env_beaconTown#a063e353c245a0a1" }, choices = {} },
      { title = "A tower of stone", when = { "env_beaconTown#25ae391238d33919" }, choices = {} },
    } },
    { id = "env_beaconTown#84f765606f3c99bc", labels = { "Come back later" }, question = "A treat for Stampy and Stacy" },
    "env_beaconTown#5c9ebfc38ed24d26",
  } },
  { title = "Tunnels", act = 1, point = 6, choices = {
    "env_caveWondersTunnels#34d31057f671a782",
    "env_caveWondersTunnels#50f7b14c46ae73ad",
  } },
  { title = "Cave Wonders", act = 1, point = 8, choices = {
    "env_caveWonders#b3c26509db813094",
  } },
  { title = "Outskirts", act = 1, point = 9, choices = {
    "env_beaconTownOutskirts#825070197318bfed",
  } },
  { title = "Champion City", act = 2, point = 11, choices = {
    "env_rivalTown#56c07e98ce753d92",
    "env_rivalTown#9429797bca7db18c",
  } },
  { title = "Stella's Vault", act = 2, point = 12, choices = {
    { ways = {
      { title = "Sneak in", when = { "env_rivalTown#c51a41b796a4375e", "env_rivalTown#d18da428c40e94d0" }, point = 12, choices = {
        "env_rivalTownTreasureRoom#450d1f77b562b637",
      } },
      { title = "Fight your way in", when = { "env_rivalTown#a6fd9797c9688787" }, point = 13, choices = {
        "env_rivalTownTreasureRoom#14c5de25e16ff74d",
      } },
    } },
  } },
  { title = "The Way Home", act = 2, point = 14, choices = {
    { ways = {
      { title = "You heard Petra out", when = { "env_beaconTownOutskirts_return#af123e4a70fbd449" }, choices = {
        "env_beaconTownOutskirts_return#b7e4537d67c2dceb",
      } },
      { title = "You two fell out", when = { "env_beaconTownOutskirts_return#947cfd07824158a6" }, choices = {
        "env_beaconTownOutskirts_return#37d3acd5b148c98c",
      } },
    } },
  } },
  { title = "Map Shop", act = 2, point = 16, choices = {
    "env_beaconTownMapShop#a0fb7a74db978367",
    "env_beaconTownMapShop#4ebe6778f7e12fb0",
    "env_beaconTownMapShop#3a6cbbc0846fd2c3",
  } },
  { title = "Order Hall", act = 2, point = 17, choices = {
    "env_orderHallTreasureRoom#b97c49b2efeaddef",
    "env_orderHallTreasureRoom#de49c7f1b4aa0da0",
  } },
  { title = "Sea Temple", act = 3, point = 21, choices = {
    "env_seaTempleInterior#c2c3ee04734953dd",
    "env_seaTempleInterior#bcf6bf286d1c921f",
    "env_seaTempleInterior#32176e23126aecc3",
  } },
  { title = "The Two Gifts", act = 3, point = 23, choices = {
    { ways = {
      { title = "The Warrior's gift", when = { "env_seaTempleInterior_center#8d927fadb17c70fc" }, choices = {} },
      { title = "The Builder's gift", when = { "env_seaTempleInterior_center#16f97f4e0890800e", "env_seaTempleInterior_center#75153adea2a5f06e" }, choices = {} },
    } },
  } },
  { title = "The Colossus", act = 3, point = 24, choices = {
    { ways = {
      { title = "Rescue Jack", when = { "env_seaTempleInterior_escape#33fecdb39983a121", "env_seaTempleInterior_escape#e3ab5859a5caac1d" }, choices = {} },
      { title = "Rescue Petra's sword", when = { "env_seaTempleInterior_escape#05294ba80d0db756" }, choices = {} },
    } },
  } },
  { title = "Founding Day", act = 3, point = 26, choices = {
    { ways = {
      { title = "Radar was in charge", when = { "env_beaconTown_return#75a8331dfa498c9e" }, choices = {
        "env_beaconTown_return#2d665b3c25886bc2",
      } },
      { title = "Nobody was in charge", when = { "env_beaconTown_return#d2ce9efd0481ac35" }, choices = {
        "env_beaconTown_return#eb4f8e440419d0ca",
      } },
    } },
    { ways = {
      { title = "Petra lost her sword", when = { "env_beaconTown_return#f4428ede7bcfee04" }, choices = {
        "env_beaconTown_return#cf0efd2cfaed6b24",
      } },
      { title = "Jack lost his eye", when = { "env_beaconTown_return#123a38bb352b14c3" }, choices = {
        "env_beaconTown_return#0acd1682e1cdf84e",
      } },
    } },
  } },
}
