// Dev-time check: run the Khronos glTF-Validator over GLBs, uncapped (maxIssues 0).
// Usage: node validate.mjs <file.glb>...   (external URIs resolve relative to each file)
// Prints one line per file with issues ("FILE<TAB>errors<TAB>warnings<TAB>CODE@pointer;..."),
// then a summary line: "SUMMARY<TAB>files<TAB>errors<TAB>warnings<TAB>{code: count}".
import fs from 'fs';
import path from 'path';
import validator from 'gltf-validator';

let files = 0, errors = 0, warnings = 0;
const codes = {};
for (const f of process.argv.slice(2)) {
  files++;
  const r = await validator.validateBytes(new Uint8Array(fs.readFileSync(f)), {
    uri: path.basename(f),
    maxIssues: 0,
    externalResourceFunction: (u) =>
      Promise.resolve(new Uint8Array(fs.readFileSync(path.join(path.dirname(f), decodeURIComponent(u))))),
  });
  const s = r.issues;
  errors += s.numErrors;
  warnings += s.numWarnings;
  for (const m of s.messages) codes[`[${m.severity}] ${m.code}`] = (codes[`[${m.severity}] ${m.code}`] ?? 0) + 1;
  if (s.numErrors || s.numWarnings) {
    const bad = s.messages.filter((m) => m.severity <= 1).slice(0, 5).map((m) => `${m.code}@${m.pointer ?? ''}`);
    console.log(`${path.basename(f)}\t${s.numErrors}\t${s.numWarnings}\t${bad.join(';')}`);
  }
}
console.log(`SUMMARY\t${files}\t${errors}\t${warnings}\t${JSON.stringify(codes)}`);
process.exit(errors ? 1 : 0);
