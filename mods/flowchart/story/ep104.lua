return {
  { title = "The Rescue", act = 1, point = 3, choices = {
    "env_sorenValley104_intro#a4f32cd2802033ad",
    "env_sorenValley104_intro#0dd1002e1f4c6225",
    { ways = {
      { title = "Gabriel fell from the storm", when = { "env_sorenValley104_intro#508802ae9ca6dc05" }, choices = {
        "env_sorenValley104_intro#4f36b55c1f117513",
      } },
      { title = "Petra fell from the storm", when = { "env_sorenValley104_intro#4a0b625728023cd1" }, choices = {
        "env_sorenValley104_intro#84cbe5a9f38e54b6",
      } },
    } },
  } },
  { title = "The Cave", act = 1, point = 5, choices = {
    { ways = {
      { title = "Gabriel lost his memory", when = { "env_forestCave_int#98b37fd8036e5220" }, choices = {
        "env_forestCave_int#876b5929714569e0",
      } },
      { title = "Petra lost her memory", when = { "env_forestCave_int#3f6f2a3fad04812e" }, choices = {
        "env_forestCave_int#b336bda5c6e4b743",
      } },
    } },
    "env_forestCave_int#68ebd4fc3d466bfa",
    "env_forestCave_int#56d4a9f9c53a0509",
    { ways = {
      { title = "Lukas has had enough", when = { "env_forestCave_int#bf68723778dfb9dc" }, choices = {
        "env_forestCave_int#8be567b879092219",
      } },
      { title = "Lukas asks for advice", when = { "env_forestCave_int#cb089646d0dc3c2c" }, choices = {
        "env_forestCave_int#596c039bd5fe2120",
      } },
    } },
    { ways = {
      { title = "Lukas leaves", when = { "env_forestCave_int#86af89e111c339ab" }, choices = {} },
      { title = "Lukas stays", when = { "env_forestCave_int#a8c74272ab48a8a9" }, choices = {} },
    } },
    "env_forestCave_int#aaef6c709a5a79dc",
    "env_forestCave_int#f28e538d1004c9d9",
    "env_forestCave_int#06f50583095dbdeb",
    "env_forestCave_int#6ce62fc487142d0d",
    "env_forestCave_int#70d0a355f4b61698",
    "env_forestCave_int#0037db600ba63c3a",
  } },
  { title = "Ivor Returns", act = 1, point = 6, choices = {
    "env_forestCave_ext#04e903cc0c2b3595",
    "env_forestCave_ext#6e81f5128da61dc0",
    "env_forestCave_ext#965c78805f46d4e3",
    "env_forestCave_ext#cf5918ddc5a56461",
  } },
  { title = "The Swamp", act = 2, point = 9, choices = {
    "env_farlandsSwamp#0108ae50d718654b",
    "env_farlandsSwamp#4388a44fdd274d39",
    "env_farlandsSwamp#752a62670275125b",
    "env_farlandsSwamp#1afd26d58c64fb8c",
  } },
  { title = "The Maze", act = 2, point = 11, choices = {
    { ways = {
      { title = "Drink the potion", when = { "env_farLandsMaze#cfea093bd80e9429", "env_farLandsMaze#bbf1a07ae6cf3f44" }, choices = {} },
      { title = "Save the potion", when = { "env_farLandsMaze#b5b2ed74fc4d87b6", "env_farLandsMaze#fd8b2a4b4efbf055" }, choices = {} },
    } },
    "env_farLandsMaze#da6245a037739d7e",
    "env_farLandsMaze#14e45aa2bb04a95b",
    "env_farLandsMaze#7c76b70f2215c6c4",
  } },
  { title = "Ivor's Cottage", act = 2, point = 13, choices = {
    "env_farlandsCottage_int#963b52ace756d846",
    "env_farlandsCottage_int#29edea57b158ee95",
    "env_farlandsCottage_int#bd8413ec512b8a66",
    { ways = {
      { title = "Gabriel is afraid", when = { "env_farlandsCottage_int#d75547683ac9a938" }, choices = {
        "env_farlandsCottage_int#2f01bf4d6a6e45e9",
      } },
      { title = "Petra is afraid", when = { "env_farlandsCottage_int#60c4d0afbf60ab07" }, choices = {
        "env_farlandsCottage_int#46ba1fa69491f7a3",
      } },
    } },
  } },
  { title = "The Truth", act = 2, point = 14, choices = {
    "env_farlandsCottageBasement#1f0235aa5f313775",
    "env_farlandsCottageBasement#cfa17b946f9d6d01",
    "env_farlandsCottageBasement#109bd7dd085a3b3e",
    "env_farlandsCottageBasement#adb50848f181b6d1",
    { ways = {
      { title = "Adamantine Impervium", when = { "env_farlandsCottageBasement#bcc24d74356adf3a" }, choices = {} },
      { title = "Star Shield", when = { "env_farlandsCottageBasement#8d6f71b445d75420" }, choices = {} },
      { title = "Dragonsbane", when = { "env_farlandsCottageBasement#0e6df4fa29547b08" }, choices = {} },
      { title = "Shield of Infinity", when = { "env_farlandsCottageBasement#ad651bc359d78e42" }, choices = {} },
      { title = "Swordbreaker", when = { "env_farlandsCottageBasement#9db185b36080624b" }, choices = {} },
      { title = "Ender Defender", when = { "env_farlandsCottageBasement#6a38e6f2cec3adfa" }, choices = {} },
      { title = "Redstone Riot", when = { "env_farlandsCottageBasement#37b9f20f432a2d0d" }, choices = {} },
      { title = "Golden Goliath", when = { "env_farlandsCottageBasement#f41f439549277bd0" }, choices = {} },
    } },
  } },
  { title = "The Way Up", act = 3, point = 20, choices = {
    "env_sorenCourtyard104Destroyed#7c8d6fa03bc4a710",
  } },
  { title = "Inside the Storm", act = 3, point = 21, choices = {
    "env_witherstormInterior#eb527d59b7526922",
  } },
  { title = "The Speech", act = 3, point = 23, choices = {
    "env_villagePyramidBeacon#7d4f3aa581b9f2ba",
    { ways = {
      { title = "Speak of the old Order", when = { "env_villagePyramidBeacon#328fbf5d83a6b06e" }, choices = {
        "env_villagePyramidBeacon#18b0e9a34bed70d0",
      } },
      { title = "Speak of the pig", when = { "env_villagePyramidBeacon#df4d4c41662cc75d" }, choices = {} },
      { title = "Speak of your friends", when = { "env_villagePyramidBeacon#04e81f0983d7269b" }, choices = {
        "env_villagePyramidBeacon#133318eff02d3806",
      } },
      { title = "Say nothing", when = { "env_villagePyramidBeacon#8f871f1b8b2c4632" }, choices = {} },
    } },
    "env_villagePyramidBeacon#559ee99017a901d2",
  } },
}
