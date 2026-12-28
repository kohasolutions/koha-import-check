#!/usr/bin/env node
// Writes TESTED.md, and the parts of README.md that state results, from the logs of the last runs. Refuses a log with a difference.
//   node tools/readme.mjs
import { execFileSync } from 'node:child_process'
import { readFileSync, writeFileSync } from 'node:fs'
const read = (f) => readFileSync(new URL(`../${f}`, import.meta.url), 'utf8')
const need = (re, text, what) => re.exec(text) ?? (() => { throw new Error(`${what} is not in the log`) })()

const agree = read('t/agreement/last-run.txt')
const size = read('t/size/last-run.txt')
if (/DIFFERS/.test(agree)) throw new Error('the agreement run has differences')
const modes = [...agree.matchAll(/^strict_sql_modes (\d): Koha (\S+), (\d+) files, (\d+) agree$/gm)]
if (modes.length !== 2 || modes.some((m) => m[3] !== m[4])) throw new Error('the agreement run is not complete')
const total = modes.reduce((n, m) => n + Number(m[4]), 0)
const agreeHead = need(/^koha-import-check (\S+), (\S+), database (\S+)$/m, agree, 'the head of the agreement run')
if (/dirty/.test(agreeHead[1])) throw new Error('the agreement run was not made with committed code')
const sizeHead = need(/^koha-import-check (\S+), (\S+)$/m, size, 'the head of the size run')
if (/dirty/.test(sizeHead[1])) throw new Error('the size run was not made with committed code')
const machine = need(/^Koha \S+, \S+, (.+?), one processor core/m, size, 'the machine')[1].replace(/\((R|TM)\)/g, '')
const mb = need(/clean\.mrc (\d+) MB/, size, 'the size of the file')[1]
const row = (name) => { const m = need(new RegExp(`^${name}: (\\d+) s, (\\d+) MB`, 'm'), size, name); return `${Math.floor(m[1] / 60)} min ${m[1] % 60} s | ${m[2]} MB` }
const table = `| 100,000 records, 150,000 items | Time | Memory |
|---|---|---|
| on the Koha server, which has 500,000 items | ${row('checked on the Koha server, 1,000 barcodes in Koha already')} |
| with a saved profile | ${row('the same file with a saved profile')} |
| with a saved profile, every item with five faults | ${row('every item with five faults, text report')} |`

let sample = ''
try {
  execFileSync('docker', ['run', '--rm', '--pull', 'never', '--network', 'none', '-v', `${new URL('..', import.meta.url).pathname}:/src:ro`, '-w', '/src', '--entrypoint', 'perl', 'koha/koha-testing:main', 'bin/koha-import-check', '--profile', 'examples/library.json', 'examples/books.mrc'], { encoding: 'utf8' })
} catch (e) { if (e.status !== 2) throw e; sample = e.stdout.trim() }
const put = (text, name, body) => { const re = new RegExp(`(<!-- ${name}:start -->)[^]*?(<!-- ${name}:end -->)`); if (!re.test(text)) throw new Error(`no ${name} markers`); return text.replace(re, (_, a, b) => `${a}${body}${b}`) }
let readme = read('README.md')
readme = put(readme, 'sample', `\n\`\`\`text\n${sample}\n\`\`\`\n`)
readme = put(readme, 'size', `\n${table}\n\nMeasured on one core of an ${machine}, a laptop processor, with a file of ${mb} MB. About 215 MB of the memory on the server is Koha itself.\n`)
readme = put(readme, 'agree', `${total} of ${total} agree`)
writeFileSync(new URL('../README.md', import.meta.url), readme)

writeFileSync(new URL('../TESTED.md', import.meta.url), `# Tested

<!-- Written by \`node tools/readme.mjs\` from t/agreement/last-run.txt and t/size/last-run.txt. Do not edit by hand. -->

## Against Koha's own import

Each file was checked with this command and then staged and imported by Koha's own code, on a throwaway copy of a database. What the
command said was compared with the rows Koha saved. Some files have one known fault each, the rest are made at random.

| | |
|---|---|
| Koha | **${modes[0][2]}** |
| Database | ${agreeHead[3]} |
| Run at | ${agreeHead[2]} |
| Code | ${agreeHead[1]} |
${modes.map((m) => `| \`strict_sql_modes\` ${m[1]}${m[1] === '0' ? ' (a normal installation)' : ''} | ${m[4]} of ${m[3]} files agree |`).join('\n')}
| Result | **${total} of ${total} agree** |

The full log is [t/agreement/last-run.txt](t/agreement/last-run.txt).

## Large files

${table}

Run at ${sizeHead[2]} with code ${sizeHead[1]}, on one core of an ${machine}. Log: [t/size/last-run.txt](t/size/last-run.txt).

## Systems

The unit tests run on Debian 12 and 13 and Ubuntu 22.04 and 24.04, with the Perl and the packages of each, on
[every change](https://github.com/kohasolutions/koha-import-check/actions). Imports were compared on Koha ${modes[0][2]} only: another release of Koha may behave
differently.
`)
