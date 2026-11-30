// Syntax-only check of every Apex class with the open-source Apex grammar.
// It does NOT compile against an org: it cannot see types, fields or limits. Compilation happens on deploy.
const { ApexParserFactory, ApexErrorListener } = require('@apexdevtools/apex-parser');
const fs = require('fs'); const path = require('path');
const dir = 'force-app/main/default/classes';
let bad = 0, n = 0;
class L extends ApexErrorListener { constructor(){ super(); this.errs=[]; } apexSyntaxError(line, col, msg){ this.errs.push(`${line}:${col} ${msg}`); } }
for (const f of fs.readdirSync(dir).filter(f => f.endsWith('.cls'))) {
  n++;
  const l = new L();
  const { parser } = ApexParserFactory.createLexerAndParser(fs.readFileSync(path.join(dir, f), 'utf8'), l);
  parser.compilationUnit();
  if (l.errs.length) { bad++; console.log('FAIL', f); l.errs.slice(0,5).forEach(e => console.log('   ', e)); } else console.log('ok  ', f);
}
console.log(`${n} files, ${bad} with syntax errors`);
process.exit(bad ? 1 : 0);
