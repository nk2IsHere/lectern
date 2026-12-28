return {
  { title = "Town in Ruins", act = 1, point = 3, choices = {
    "env_beaconTownDamaged#47d6e9aeb569e9b2",
  } },
  { title = "Rebuilding", act = 1, point = 7, choices = {
    "env_beaconTownRebuilt#fffbb62fdc4dd184",
    "env_beaconTownRebuilt#d1fcd4c815e67484",
  } },
  { title = "Snowy Forest", act = 2, point = 10, choices = {
    "env_wonderlandForest#c58d0f9c39ef091d",
    "env_wonderlandForest#8e74a6e3f4cf2e83",
  } },
  { title = "Wonderland", act = 2, point = 11, choices = {
    "env_wonderland#6203142dbb8445e5",
    "env_wonderland#d3839fd31b4fb8fb",
  } },
  { title = "Three Trials", act = 2, point = 12, choices = {
    "env_wonderlandHub#3ac7bf1781890766",
  } },
  { title = "Split Up", act = 2, point = 14, choices = {
    { ways = {
      { title = "With Petra and Jack", when = { "env_wonderlandHub#322f2e9637f6d164" }, point = 14, choices = {
        "env_wonderlandRideA#6195b6fcc231f806",
        "env_wonderlandRideA#3cb8137d3ec75cd0",
      } },
      { title = "With Lukas and Radar", when = { "env_wonderlandHub#12d89de2c782c2d0" }, point = 16, choices = {
        "env_wonderlandRideB#a7949f4f39189103",
      } },
    } },
  } },
  { title = "The Last Trial", act = 3, point = 20, choices = {
    "env_wonderlandRideC#b8874016ab45b5e5",
  } },
  { title = "The Spire", act = 3, point = 22, choices = {
    "env_wonderlandSpire#723d7847b527329a",
  } },
  { title = "Breaking Out", act = 3, point = 23, choices = {
    "env_wonderlandSpire_escape#08228c875e36ae3e",
  } },
}
