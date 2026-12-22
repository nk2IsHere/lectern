return {
  { title = "The Treehouse", act = 1, point = 3, choices = {
    "env_forestTreehouse#c2c8fd5de28f0877",
    "env_forestTreehouse#9b5141f38a2d3a0b",
    "env_forestTreehouse#32cd18ddef46b1a2",
    "env_forestTreehouse#cf2a4a0efbdc06ae",
    "env_forestTreehouse#8707de0ba62b9e49",
  } },
  { title = "Building Contest", act = 1, point = 5, choices = {
    "env_forestStage#f3f6e4914604433c",
    "env_forestStage#33e1ff85ee6f5a0a",
    "env_forestStage#85e313550ef6b3fc",
    "env_forestStage#3375bee753053a79",
    "env_forestStage#bfc2088881ab339e",
  } },
  { title = "Finding Reuben", act = 1, point = 6, choices = {
    "env_wilderness#0bc0974aeca78476",
    "env_wilderness#ff6dcfd95b89be96",
  } },
  { title = "The Mine Bridge", act = 1, point = 8, choices = {
    "env_wildernessMine#1fb9db46bfea9961",
    "env_wildernessMine#bb7289277cabafe9",
  } },
  { title = "EnderCon", act = 2, point = 10, choices = {
    "env_townFair#ba3d6c07ca8ce6ad",
    { ways = {
      { title = "You won the contest", when = { "env_townFair#41faba3d1371310e", "env_wildernessMine#f18c5dabba4e2045" }, choices = {
        "env_townFair#c753c9ac24e52bce",
      } },
      { title = "You lost the contest", when = { "env_townFair#ca47ccc67c251582" }, choices = {
        "env_townFair#bac30d0727f28527",
      } },
    } },
    "env_townFair#914af50aa1890423",
    "env_townFair#8b91007929590ac7",
  } },
  { title = "Ivor's Lab", act = 2, point = 11, choices = {
    "env_townFairHallBackstage#6996e56f94921477",
    "env_townFairHallBackstage#a28e1387edff4936",
    "env_townFairHallBackstage#935da2fd94347c39",
    "env_townFairHallBackstage#b4bad9c78943236e",
  } },
  { title = "Gabriel's Speech", act = 2, point = 12, choices = {
    "env_townFairHall#be599aaa356f97e2",
    "env_townFairHall#7e5dd1dc4c6dd8e0",
  } },
  { title = "The Escape", act = 2, point = 16, choices = {
    "env_wildernessTile#52344b688efc163c",
    { ways = {
      { title = "Rescue Petra", when = { "env_wildernessTile#d047a324b12d0e0d" }, choices = {} },
      { title = "Rescue Gabriel", when = { "env_wildernessTile#849f4cd9f748826b" }, choices = {} },
    } },
  } },
  { title = "The Nether", act = 3, point = 19, choices = {
    "env_theNetherArrival#0eba9a0f006d5979",
    "env_theNetherStation#c2ed852dbf87ad20",
  } },
  { title = "The First Night", act = 3, point = 22, choices = {
    "env_templeHubNight#9e23600572646480",
    "env_templeHubNight#ebc1e2995685b1fd",
    "env_templeHubNight#6ea158affa455f13",
  } },
  { title = "The Temple", act = 3, point = 23, choices = {
    { ways = {
      { title = "Lukas spent the night", when = { "env_templeHub#715986b3f739e724" }, choices = {} },
      { title = "Lukas came back", when = { "env_templeHub#01966d7b43efdd0b" }, choices = {
        { id = "env_templeHub#dbe5f84146e38895", labels = { "Wonder that he is here" } },
        { id = "env_templeHub#73436ec756c5563b", labels = { "", "", "Tell him to stay away" } },
      } },
    } },
    { ways = {
      { title = "Look for Magnus", when = { "env_templeHubInterior#c375ae80f251a630" }, choices = {} },
      { title = "Look for Ellegaard", when = { "env_templeHubInterior#8f21bdd0678d40b6" }, choices = {} },
    } },
  } },
}
