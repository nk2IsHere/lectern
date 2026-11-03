// S2a probe: runs Khronos' glTF validator over GLB files (images are
// external and not loaded) and prints each file's error/warning counts and
// the distinct messages.
// NODE_PATH=<dir with gltf-validator> node khronos_validate.js <file.glb>...
const fs = require('fs');
const validator = require('gltf-validator');

(async () => {
  let bad = 0;
  const messages = {};
  for (const f of process.argv.slice(2)) {
    const r = await validator.validateBytes(new Uint8Array(fs.readFileSync(f)), {
      externalResourceFunction: () => Promise.reject(new Error('external')),
      maxIssues: 50,
      ignoredIssues: ['IO_ERROR', 'UNUSED_OBJECT'],
    });
    const i = r.issues;
    if (i.numErrors) bad++;
    console.log(`${f.split('/').pop()}: ${i.numErrors} errors, ${i.numWarnings} warnings`);
    for (const m of i.messages) {
      if (m.severity <= 1) messages[`${m.code}: ${m.message}`] = (messages[`${m.code}: ${m.message}`] || 0) + 1;
    }
  }
  for (const [m, n] of Object.entries(messages)) console.log(`  ${n}x ${m}`);
  console.log(`files with errors: ${bad}`);
})();
