return {
  { title = "Jungle Temple", act = 1, point = 2, choices = {
    "env_jungleFortressNight#1140adb2a8de1d49",
    "env_jungleFortressNight#2905260f01f22d06",
    "env_jungleFortressNight#e9bbdc7528671be0",
    "env_jungleFortressNight#1120697e21516016",
    "env_jungleFortressNight#df25d174d202d76a",
  } },
  { title = "Ivor's New House", act = 1, point = 6, choices = {
    "env_villagePyramidBeacon105#a32093a31590ea7d",
    "env_villagePyramidBeacon105#c1b92ab1c26b0f06",
    "env_villagePyramidBeacon105#312e50afef707c19",
  } },
  { title = "Treasure Hall", act = 1, point = 7, choices = {
    { ways = {
      { title = "Lukas makes peace", when = { "env_orderHallTreasureRoom#7c389fd113ff507f" }, choices = {
        "env_orderHallTreasureRoom#14b9d913e4645079",
        "env_orderHallTreasureRoom#c4b1c399c3048bee",
      } },
      { title = "Lukas drops by", when = { "env_orderHallTreasureRoom#e62437661b726e19" }, choices = {
        "env_orderHallTreasureRoom#e04a6f66e5d90896",
      } },
    } },
    "env_orderHallTreasureRoom#8fa374b82c254ea2",
    "env_orderHallTreasureRoom#b1c46051be83a725",
  } },
  { title = "Into the Portal", act = 1, point = 8, choices = {
    "env_jungleFortress#222c05d0013c62d1",
    "env_jungleFortress#2904827456bc89e5",
    "env_jungleFortress#cfb754a1483f37ee",
  } },
  { title = "Sky City", act = 2, point = 11, choices = {
    "env_skylandTown#a0f626abd62eddd3",
    "env_skylandTown#118abe16db8627f0",
    "env_skylandTown#2c4191f658133d0c",
    "env_skylandTown#6226045f47af0367",
  } },
  { title = "Two Leaders", act = 2, point = 13, choices = {
    { ways = {
      { title = "Hide with Milo", when = { "env_skylandSpeakeasy#93eec665ce5ab818" }, point = 13, choices = {
        "env_skylandSpeakeasy#6d1dbecabe0b8b95",
        "env_skylandSpeakeasy#96c53874f361c3bd",
        "env_skylandSpeakeasy#2843c12525972918",
        "env_skylandSpeakeasy#909c7038dbe36875",
        "env_skylandSpeakeasy#2e53f859b9972852",
      } },
      { title = "Face the Founder", when = { "env_skylandThroneRoom#f51e15e0fe0ec621" }, point = 14, choices = {
        "env_skylandThroneRoom#d86859ff9d3d7dc6",
        "env_skylandThroneRoom#859a10c9f6e0c85b",
        "env_skylandThroneRoom#57220c31754f4ab7",
        "env_skylandThroneRoom#af4f3b4720d66e99",
        "env_skylandThroneRoom#38a20f80c1bc5413",
        "env_skylandThroneRoom#bfe8653435db8e7d",
      } },
    } },
  } },
  { title = "The Eversource", act = 2, point = 16, choices = {
    { ways = {
      { title = "In through the walls", when = { "env_skylandSpeakeasy#93eec665ce5ab818" }, point = 16, choices = {
        "env_skylandThroneRoomNight#19959583915602ab",
      } },
      { title = "Out of the dungeon", when = { "env_skylandThroneRoom_dungeon#00bd3fc9cb2643f1" }, point = 15, choices = {
        "env_skylandThroneRoom_dungeon#ef4f56472781d4c1",
        "env_skylandThroneRoom_dungeon#d4265940cf04e3c3",
        "env_skylandThroneRoom_dungeon#dfaf3504a31b7909",
        "env_skylandThroneRoomNight#d945cecbc4641595",
        "env_skylandThroneRoomNight#48a49df7f23a5822",
      } },
    } },
    "env_skylandThroneRoomNight#90d96221a286df46",
    "env_skylandThroneRoomNight#77af480343075aed",
  } },
  { title = "The Ground", act = 3, point = 19, choices = {
    "env_newWorld#a295e08d3a736362",
    "env_newWorld#c51dc952daf2b53e",
    "env_newWorld#3f0fa13c6cab3d7c",
    "env_newWorld#4c62955056796d8a",
  } },
  { title = "Aiden's Fate", act = 3, point = 20, choices = {
    "env_skylandTownDestroyed#ccc0d23d96cddc59",
    "env_skylandTownDestroyed#5f232506c1673f4d",
  } },
  { title = "A New Home", act = 3, point = 23, choices = {
    "env_newWorld_return#42906a230cde05bc",
    "env_newWorld_return#721b8f6b0c3fb8e2",
  } },
}
