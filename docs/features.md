# Lectern's features

Lectern is the player of mcsm. It plays Minecraft: Story Mode, Season One and Season Two, from your own copies of the
games. Both seasons play from a new game to their end: Season One's eight episodes and the Order Hall treehouse, Season
Two's five episodes and the treasure room. Your choices carry over from episode to episode and from Season One into
Season Two, as in the original. Each episode was played through and compared with the shipped game scene by scene, on
each branch that a choice opens. Jesse is male or female, as in the original.

| Part | Today |
|---|---|
| Main menu | One main menu for both seasons in Season Two's style, over the season's live 3D key art: Continue, the episodes of both seasons, save files with pictures of their moments, Your Choices, settings, credits and About |
| Saves | Checkpoints as the original makes them, any number of save files, continue from the newest |
| Controls | Keyboard and mouse, or a game controller with Xbox, PlayStation or Nintendo button prompts that follow the controller in use; every key and button can be bound again |
| Picture | The original's look at your display's full resolution, with its quality settings exposed, a render scale and optional HDR output. Vibrant Visuals, off by default, gives both seasons new light, shadows, skies, water and glass after Minecraft's look of that name, with four quality levels and a light of its own for each scene |
| Sound | The original's mix, on stereo, 5.1 or 7.1 outputs of your choice, with a volume each for music, voices, effects and ambience |
| Mods | Add a mod from a zip or a folder in Settings, turn it on or off and change its options. A mod can add Lua beside the game's scripts, screens and buttons in the pause menu and replace textures ([guide](modding.md)). A mod can also be a program written in Dart, which can do more and starts only after a warning and your consent. Five mods come with Lectern: Original Game Fixes corrects faults of the original games, the Flowchart shows each episode's choices with your path and plays on from any of them, the Dialog Log keeps what was said, Story Mode Extras has small additions, each with its own switch, and Free Combat plays some fights by Minecraft's rules, with free steps, a dodge and a parry, sword, shield and bow, blocks to build with, friends to rescue and creepers, archers and other special enemies: the first night and the horde before the fortress in Season One's Episodes 1 and 5, the street fights of Season Two's Episode 2 and the spiders of its Episode 4. The last two mods are off until you turn them on |
| Platforms | macOS (Apple Silicon and Intel, on Metal), Windows and Linux (x64 and Arm, on Vulkan) |
| Game versions | The GOG releases of Season One (`GameApp.exe`, build "101 2015-RC 2016.05.17") and Season Two (`Minecraft2.exe`) |
| Bug reports | F12 saves a screenshot, the game's state and your exact input up to that moment under `data/runs/`. The report replays your game to that moment exactly |

The game folder that Lectern makes is converted from the original's files. Do not share it: anyone who wants to play
needs their own copy of the game. Everything converted is under `data/` or your `MCSM_DATA`, which git ignores.

The pictures of the README are our own compositions: frames of our renderer, framed and graded in our style by
`tools/readme_images/`.
