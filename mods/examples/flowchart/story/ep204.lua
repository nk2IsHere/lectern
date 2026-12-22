return {
  { title = "The Dark Tower", act = 1, point = 3, choices = {
    "env_underneathTower#86c0b8aed6e1e8d5",
  } },
  { title = "The Oasis", act = 1, point = 4, choices = {
    { ways = {
      { title = "Nurm came along", when = { "env_underneathXaraTown#85a1e7722cee0ae6" }, choices = {
        "env_underneathXaraTown#5954e491d9506af8",
      } },
      { title = "Lluna came along", when = { "env_underneathXaraTown#47b83b44a66f7ae6" }, choices = {
        "env_underneathXaraTown#88dc6fc0abefab27",
      } },
    } },
  } },
  { title = "The Cliffs", act = 1, point = 5, choices = {
    { ways = {
      { title = "Pay the scavengers", when = { "env_underneathCliffs#88a4ebd2fb490979" }, choices = {} },
      { title = "Refuse to pay", when = { "env_underneathCliffs#35244ca7d551b5e8", "env_underneathCliffs#16567159dd17eddf" }, choices = {} },
    } },
  } },
  { title = "Fred's Keep", act = 2, point = 7, choices = {
    "env_underneathFredTown#2c5e26eb24f877d2",
    "env_underneathFredTown#45a7f20931c332b3",
    "env_underneathFredTown#5e5d730358bea15a",
  } },
  { title = "The Contest", act = 2, point = 8, choices = {
    "env_underneathFredTown#3a17481045d65548",
    "env_underneathFredTown#3b50db4a6032393f",
  } },
  { title = "Minecart Ride", act = 2, point = 11, choices = {
    { ways = {
      { title = "Jack stayed behind", when = { "env_underneathRoad#7dfa93f4baa04870" }, choices = {
        "env_underneathRoad#b922fa68fc68dd27",
      } },
      { title = "Jack is missing", when = { "env_underneathRoad#509735a94c6163f9" }, choices = {
        "env_underneathRoad#b9f65c8901b724ac",
      } },
    } },
    "env_underneathRoad#a4351cbe7f7f4e2b",
    "env_underneathRoad#16775879a2b03cc5",
  } },
  { title = "Romeo's Town", act = 2, point = 12, choices = {
    "env_underneathRomeoTown#78bb8f900c0c83a4",
    "env_underneathRomeoTown#1ed5c02936c6cd27",
  } },
  { title = "The Cabin", act = 3, point = 17, choices = {
    "env_underneathAdminCabin#5b372c57301c5c8c",
    "env_underneathAdminCabin#663877a96a9e47dc",
    { ways = {
      { title = "Promise to join Petra", when = { "env_underneathAdminCabin#389cb7274bb0cc0e", "env_underneathAdminCabin#d0bca4be920283d8" }, choices = {} },
      { title = "Promise to wait for her", when = { "env_underneathAdminCabin#bc3ba978a08c8127", "env_underneathAdminCabin#e5ba9ba68702dcac" }, choices = {} },
      { title = "Promise nothing", when = { "env_underneathAdminCabin#211e6fb7ed7e4a04", "env_underneathAdminCabin#b5c66ed42c5c0e5f" }, choices = {} },
    } },
  } },
  { title = "The Way Home", act = 3, point = 20, choices = {
    "env_underneathXaraTown_return#e5a3f3d8709c0392",
    { ways = {
      { title = "Radar holds the portal", when = { "env_underneathXaraTown_return#34141abee7a5eb65", "env_underneathXaraTown_return#4bf1960de94d35b7" }, choices = {} },
      { title = "The Keep's people stay", when = { "env_underneathXaraTown_return#628c923b040f1abd" }, choices = {} },
    } },
  } },
}
