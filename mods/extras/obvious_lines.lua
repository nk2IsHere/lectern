-- The lines that the option Fewer Obvious Lines leaves out, by their number in the texts of the game. In each of them
-- Jesse alone speaks and only says what the player does or has just done. A line that is the only answer to a look, a
-- hint, a joke or a word about the story is not here. Places with several such lines have all of them here or none.
-- The numbers are texts, as a number of the game's Lua holds seven digits and would mean the lines beside it too.
-- The value is the second of its scene at which a scene ends that shows nothing but Jesse with the words. With false the
-- whole scene plays, as something else happens in it.
return {
  -- Ep102. The player has picked what the tower is built of: wood, stone and wool.
  ["367159705"] = false,
  ["367159706"] = false,
  ["367159707"] = false,

  -- Ep104. The sticks are made, and the planks are out of the chest.
  ["367293711"] = false,
  ["367293750"] = false,
  -- The redstone block is made, in two states of the place.
  ["367290323"] = false,
  ["367290768"] = false,
  -- The blocks from the chest in the cave.
  ["367279701"] = false,
  -- Before the crafting table of the basement.
  ["367298664"] = 0,
  -- What goes into the hopper: the tears, the crystals, the lantern, the ice and the egg, each with a second line.
  ["367298619"] = 0,
  ["367298644"] = 0,
  ["367298628"] = 0,
  ["367298645"] = 0,
  ["367298640"] = 0,
  ["367298646"] = 0,
  ["367298633"] = 0,
  ["367298650"] = 0,
  ["367298636"] = 0,
  ["367298655"] = 0,

  -- Ep105. Before the golem is built, and before the crafting tables of the inn and of the throne room.
  ["367428691"] = 1.2,
  ["367428493"] = 1.9,
  ["367433063"] = false,

  -- Ep107. Before the crafting table of the dug up town. The chest in the lab has two lines.
  ["367543193"] = 1.2,
  ["367539243"] = false,
  ["367539316"] = false,

  -- Ep108. The table is built, and the bread is next.
  ["367674853"] = false,

  -- Ep201. The sea lantern is made.
  ["386024290"] = false,

  -- Ep202. Before the statue is built and before the crafting table. Then the string from the cobwebs, and the arrows,
  -- to which a bow belongs.
  ["386364508"] = false,
  ["386364628"] = 1.5,
  ["386371709"] = false,
  ["386372115"] = false,

  -- Ep203. One mushroom of the two is found, the red one first or the brown one first.
  ["386512262"] = false,
  ["386512263"] = false,
  -- At the wall with the button, and at the first press of each of the three buttons, which move blocks in the frame.
  ["386513630"] = 4,
  ["386513839"] = 0,
  ["386513824"] = 0,
  ["386513838"] = 0,

  -- Ep204. Before the crafting table, and the sticks from the two bushes.
  ["386603340"] = false,
  ["386603493"] = false,
  ["386603497"] = false,

  -- Ep205. Before the crafting table, and the sugar cane.
  ["386687423"] = 1.2,
  ["386687416"] = false,
  -- What goes into the frame of the terminal, the first and the second item, each in two states.
  ["386708122"] = false,
  ["386708123"] = false,
  ["386708132"] = false,
  ["386708133"] = false,
}
