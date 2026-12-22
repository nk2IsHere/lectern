return {
  { title = "Warden's Office", act = 1, point = 5, choices = {
    "env_prisonOffice#659a49da86ce86cb",
    "env_prisonOffice#8a7a8a84e72cfe0d",
    "env_prisonOffice#3850c2f3121eebc5",
  } },
  { title = "Mush Room", act = 1, point = 6, choices = {
    "env_prisonMushRoom#f2278dff6b0e032d",
    { ways = {
      { title = "The Warden's helper", after = { "env_prisonOffice#659a49da86ce86cb", 1 }, choices = {
        "env_prisonMushRoom#ad1287095b0138ff",
      } },
      { title = "The rebel", after = { "env_prisonOffice#659a49da86ce86cb", 2 }, choices = {
        "env_prisonMushRoom#f4b705a7bcccf03e",
      } },
    } },
  } },
  { title = "Zombie Mine", act = 2, point = 9, choices = {
    { ways = {
      { title = "On guard duty", when = { "env_prisonZombieMine#0978e27b9a267908" }, choices = {
        "env_prisonZombieMine#8b1f5008e8a9a83b",
      } },
      { title = "Among the prisoners", when = { "env_prisonZombieMine#90605e7aaa18ee6e" }, choices = {
        "env_prisonZombieMine#f56efbedb235b290",
      } },
    } },
    "env_prisonZombieMine#ebc210a8501c7ab4",
    "env_prisonZombieMine#1f592c02a570b30a",
    "env_prisonZombieMine#89b650f3e76c5de5",
    "env_prisonZombieMine_admin#2809924ed59f8c8c",
  } },
  { title = "Prisoner X", act = 2, point = 13, choices = {
    "env_prisonCellXara#7b8695fab41e953e",
  } },
  { title = "One Stays Behind", act = 3, point = 16, choices = {
    { ways = {
      { title = "Nurm took her place", when = { "env_prisonCellXara#ba7b708ab99f9d87", "env_prisonCellXara#e038ec6413d1a92b" }, choices = {
        "env_prisonHallway#2c8cfd3d1f7b64cb",
      } },
      { title = "Lluna took her place", when = { "env_prisonCellXara#547305b95b8dba5a", "env_prisonCellXara#0209b77743ecee9c" }, choices = {
        "env_prisonHallway#9a4018dbb4b60568",
      } },
    } },
  } },
  { title = "Prison Break", act = 3, point = 17, choices = {
    "env_prisonMaze_return#f0af530595b40fc7",
  } },
}
