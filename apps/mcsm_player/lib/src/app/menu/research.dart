// The Research tab's data. It lists the outside work on the formats of
// Telltale and FMOD that the format facts cite as [SRC …] tags and the
// tools that ran and examined the shipped games. README.md's
// Acknowledgements lists the same entries.

/// One project for the Research tab with its [name], its [author] as the
/// project itself gives it, the part of the port it helped with and its
/// page.
typedef MenuResearch = ({
  String name,
  String author,
  String helped,
  String url,
});

/// The published research on the games' formats.
const researchSources = <MenuResearch>[
  (
    name: 'ttarchext',
    author: 'Luigi Auriemma',
    helped:
        'The archives, Telltale\'s variant of Blowfish and the headers of '
        'encrypted Lua scripts.',
    url: 'https://aluigi.altervista.org/papers.htm#ttarchext',
  ),
  (
    name: 'TelltaleToolLib',
    author: 'Lucas Saragosa',
    helped:
        'Blowfish, the MetaStream format, type CRCs, the layouts of '
        'textures and meshes and the enums of dialogs.',
    url: 'https://github.com/LucasSaragosa/TelltaleToolLib',
  ),
  (
    name: 'Telltale Editor',
    author: 'Lucas Saragosa',
    helped:
        'Blowfish, the engine\'s Lua functions and the resource '
        'descriptions.',
    url: 'https://github.com/LucasSaragosa/Telltale-Editor',
  ),
  (
    name: 'Telltale Tool - Debunked',
    author: 'Lucas Saragosa',
    helped: 'The archive cipher and the structure of the engine.',
    url: 'https://github.com/LucasSaragosa/TelltaleToolPaper',
  ),
  (
    name: 'TelltaleToolKit',
    author: 'Ivan Panayotov',
    helped:
        'The layouts of TTArchive2 archives and of their resource entries '
        'and the version database of the games\' types.',
    url: 'https://github.com/iMrShadow/TelltaleToolKit',
  ),
  (
    name: 'Telltale Lua Scripting Documentation',
    author: 'David Matos',
    helped: 'The list of the engine\'s Lua functions.',
    url: 'https://github.com/frostbone25/TelltaleLuaScriptingDocumentation',
  ),
  (
    name: 'FModBankParser',
    author: 'Masusder',
    helped: 'The records of FMOD banks and their version gates.',
    url: 'https://github.com/Masusder/FModBankParser',
  ),
  (
    name: 'Salt',
    author: 'Yretenai',
    helped: 'The names of fields in FMOD banks.',
    url: 'https://github.com/neptuwunium/Salt',
  ),
  (
    name: 'vgmstream',
    author: 'The vgmstream authors',
    helped: 'The layout of FSB5 sound banks and their codec ids.',
    url: 'https://vgmstream.org',
  ),
];

/// The tools that ran and examined the shipped games during the port.
const researchTools = <MenuResearch>[
  (
    name: 'Wine',
    author: 'The Wine project authors',
    helped:
        'Runs the shipped games on Linux, where the port compares its '
        'frames and values with theirs.',
    url: 'https://www.winehq.org',
  ),
  (
    name: 'DXVK',
    author: 'Philip Rebohle',
    helped: 'Runs the games\' Direct3D 9 and 11 on Vulkan under Wine.',
    url: 'https://github.com/doitsujin/dxvk',
  ),
  (
    name: 'RenderDoc',
    author: 'Baldur Karlsson',
    helped: 'Captures of the games\' frames, passes and shaders.',
    url: 'https://renderdoc.org',
  ),
  (
    name: 'apitrace',
    author: 'Jose Fonseca',
    helped: 'Traces of the games\' Direct3D calls.',
    url: 'https://apitrace.github.io',
  ),
  (
    name: 'unluac',
    author: 'tehtmi',
    helped:
        'The reference text for the decompiled views of the games\' Lua '
        'scripts.',
    url: 'https://sourceforge.net/projects/unluac/',
  ),
  (
    name: 'Capstone',
    author: 'Nguyen Anh Quynh',
    helped: 'Disassembly of the games\' executables.',
    url: 'https://www.capstone-engine.org',
  ),
  (
    name: 'Unicorn',
    author: 'Nguyen Anh Quynh and Dang Hoang Vu',
    helped: 'Emulation of single functions of the executables.',
    url: 'https://www.unicorn-engine.org',
  ),
  (
    name: 'pefile',
    author: 'Ero Carrera',
    helped: 'Reading the sections and tables of the executables.',
    url: 'https://github.com/erocarrera/pefile',
  ),
];
