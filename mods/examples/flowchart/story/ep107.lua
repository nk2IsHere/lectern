return {
  { title = "The Argument", act = 1, point = 3, choices = {
    "env_portalHallway#656d4e198bd7ec03",
    "env_portalHallway#0574dbbb05c7f189",
    "env_portalHallway#732c8dbde74600e8",
  } },
  { title = "The Desert", act = 1, point = 4, choices = {
    { ways = {
      { title = "Petra stayed", when = { "env_badlandsOutskirts#a300703d16369c43" }, choices = {
        "env_badlandsOutskirts#4435e96d6205759d",
      } },
      { title = "Petra went ahead", when = { "env_badlandsOutskirts#ca1d5a859e07a7a1" }, choices = {
        "env_badlandsOutskirts#9fbfe2d3afd1f8f1",
        "env_badlandsOutskirts#bc707938b2eb7841",
      } },
    } },
    "env_badlandsOutskirts#3370aacdbcefb289",
    "env_badlandsOutskirts#6c03009723da2d0a",
    "env_badlandsOutskirts#8f3cbf25d8d9def7",
  } },
  { title = "Crown Mesa", act = 1, point = 6, choices = {
    "env_badlandsTown#bce617cc442534b5",
    "env_badlandsTown#ae3466ab146b8991",
  } },
  { title = "Meeting PAMA", act = 1, point = 8, choices = {
    "env_badlandsTown_pamaIntro#ee9b48a89e25b045",
    "env_badlandsTown_pamaIntro#659b72831a79df07",
    "env_badlandsTown_pamaIntro#7d1a53c9b7eb120e",
    "env_badlandsTown_pamaIntro#fa694e616be5c941",
    "env_badlandsTown_pamaIntro#b7907fb088a0b8d7",
  } },
  { title = "On the Run", act = 2, point = 11, choices = {
    "env_badlandsMaze#d7ade151a7e427da",
  } },
  { title = "Harper's Tunnel", act = 2, point = 13, choices = {
    "env_labMesaUnderground#277fabf8efa2c222",
    "env_labMesaUnderground#31f7dd34bf97b011",
    "env_labMesaUnderground#4436f37283cfa33a",
    "env_labMesaUnderground#9304486422776970",
  } },
  { title = "Harper's Lab", act = 2, point = 15, choices = {
    { ways = {
      { title = "You freed Petra", when = { "env_labMesaUnderground#e5b7d88996220803", "env_labMesaInterior#1538b02fa00a4be7" }, choices = {
        "env_labMesaInterior#7410b7b61a4da1bd",
        "env_labMesaInterior#f5bafa389108a632",
      } },
      { title = "You freed Lukas", when = { "env_labMesaInterior#a2a20fa84158e4a9" }, choices = {
        "env_labMesaInterior#80a1d5329e0e249d",
        "env_labMesaInterior#d2315afdbe1f00c5",
      } },
    } },
    "env_labMesaInterior#33a7795e0c757e54",
  } },
  { title = "The Plan", act = 2, point = 17, choices = {
    "env_badlandsTownExcavated#da0a187a425d4f61",
  } },
  { title = "Three Potions", act = 3, point = 22, choices = {
    "env_badlandsTownExcavated_attack#8a5d11491c888f2a",
  } },
  { title = "PAMA's Core", act = 3, point = 23, choices = {
    "env_badlandsTownConstruct#79556c0f44416e06",
    "env_badlandsTownConstruct#b45a372dd5ab66ce",
    { ways = {
      { title = "Lukas wakes up", when = { "env_badlandsTownConstruct#0fe43101a1c2dcb0" }, choices = {
        "env_badlandsTownConstruct#9d4f746cc3351194",
      } },
      { title = "Petra wakes up", when = { "env_badlandsTownConstruct#e9247fbfe151ce82" }, choices = {
        "env_badlandsTownConstruct#3a74bc7077845c4c",
      } },
    } },
  } },
  { title = "A New Day", act = 3, point = 25, choices = {
    "env_badlandsTownExcavatedDawn#5296fbf670f37c6f",
    "env_badlandsTownExcavatedDawn#0a60731b0395456c",
    { ways = {
      { title = "Harper stays in town", when = { "env_badlandsTownExcavatedDawn#711dc3ad89d49760" }, choices = {} },
      { title = "Harper comes along", when = { "env_badlandsTownExcavatedDawn#c650ea8fd2b0a4c9" }, choices = {} },
    } },
  } },
}
