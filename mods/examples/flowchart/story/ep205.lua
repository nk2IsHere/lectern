return {
  { title = "The Tunnel Back", act = 1, point = 3, choices = {
    { ways = {
      { title = "Xara is at peace", when = { "env_caveWonders#b180843d0aea2203" }, choices = {
        "env_caveWonders#2993cdfcecb2cd20",
      } },
      { title = "Xara ran ahead", when = { "env_caveWonders#e7b095810edaa986" }, choices = {
        "env_caveWonders#abea06ba2fdce15c",
      } },
    } },
  } },
  { title = "Map Shop", act = 1, point = 5, choices = {
    { ways = {
      { title = "Champion City is gone", when = { "env_beaconTownMapShopTwisted#4af34859275e46ec", "env_beaconTownMapShopTwisted#a9e28ba90714eb06" }, choices = {
        "env_beaconTownMapShopTwisted#c7443bf6fa77e501",
      } },
      { title = "Xara is gone", when = { "env_beaconTownMapShopTwisted#87d8368bd69e283d" }, choices = {
        "env_beaconTownMapShopTwisted#869d69c4c890239f",
      } },
    } },
    "env_beaconTownMapShopTwisted#0f2e5da664490314",
    "env_beaconTownMapShopTwisted#46fb43d89cac89f1",
    "env_beaconTownMapShopTwisted#f8327af2ffe68821",
  } },
  { title = "Finding Stella", act = 2, point = 8, choices = {
    "env_beaconTownTwisted_hunt#8c71be3918d80c3b",
    { id = "env_beaconTownTwisted_hunt#27d20cb2158f7fb3", labels = { "Win Wink over" } },
    "env_beaconTownTwisted_hunt#ceae15f8f1a724c4",
  } },
  { title = "Backstage", act = 2, point = 9, choices = {
    { ways = {
      { title = "Binta came along", when = { "env_beaconTownTwistedNight#f075217e84c7ad7f" }, choices = {
        "env_beaconTownTwistedNight#f1989faf8c99d071",
      } },
      { title = "Radar came along", when = { "env_beaconTownTwistedNight#be1fbbe6da449861" }, choices = {
        "env_beaconTownTwistedNight#aa2ba54ec1cb96b8",
      } },
    } },
  } },
  { title = "Tower Prison", act = 2, point = 12, choices = {
    "env_towerPrisonTwisted#b29f6c3e836315ad",
  } },
  { title = "The Impostor", act = 2, point = 13, choices = {
    { ways = {
      { title = "Attack with the Ocelots", when = { "env_towerOfficeTwisted#8abfa052dc5adb93" }, choices = {} },
      { title = "Face him alone", when = { "env_towerOfficeTwisted#600d3cb3829ae69e" }, choices = {} },
    } },
    { ways = {
      { title = "Provoke him", when = { "env_towerOfficeTwisted#0dc858cc7fe8d5cb" }, choices = {
        "env_towerOfficeTwisted#8c96f929d60fd65a",
      } },
      { title = "Reason with him", when = { "env_towerOfficeTwisted#a05e6b62b42de0d1" }, choices = {
        "env_towerOfficeTwisted#a56032d129277617",
      } },
    } },
  } },
  { title = "The Last Mask", act = 3, point = 22, choices = {
    "env_terminalMontage#95763090231e0038",
  } },
  { title = "Romeo's Fate", act = 3, point = 24, choices = {
    "env_terminalControlCenter_return#d076bbc31b1532f1",
  } },
  { title = "Aftermath", act = 3, point = 25, choices = {
    { ways = {
      { title = "Romeo looks for Xara", when = { "env_towerOfficeTwisted_return#4fcf111a0a1499d4" }, choices = {
        "env_towerOfficeTwisted_return#8c267e12ecf11750",
      } },
      { title = "Romeo mourns Xara", when = { "env_towerOfficeTwisted_return#0e8d02af452e6717" }, choices = {
        "env_towerOfficeTwisted_return#424437104ba1674c",
      } },
      { title = "Romeo gave his life", when = { "env_towerOfficeTwisted_return#70c285c275fa18cb" }, choices = {
        "env_towerOfficeTwisted_return#d0acc5176c12aa01",
      } },
      { title = "Romeo was left behind", when = { "env_towerOfficeTwisted_return#a652a80cf7950f08" }, choices = {
        "env_towerOfficeTwisted_return#4b6eeec838ebdf1d",
      } },
    } },
  } },
  { title = "Farewell", act = 3, point = 26, choices = {
    "env_beaconTownTwisted_return#4d897761e0bbb436",
    { ways = {
      { title = "Keep leading the town", when = { "env_beaconTownTwisted_return#243bc43d80467e30" }, choices = {} },
      { title = "Leave with Petra", when = { "env_beaconTownTwisted_return#8294a571339d39f3" }, choices = {} },
    } },
  } },
}
