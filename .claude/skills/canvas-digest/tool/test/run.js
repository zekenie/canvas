// The tool's tests:   jsc test/run.js     node test/run.js     (jsc test/run.js -- 2/8, or node test/run.js 2/8: part 2 of 8, counting from 0)
// `node test/run.js record` writes test/fixtures/drawn.json, what the documents the tests draw come out as, for both engines to be held to.
// A classic script, as import() finds the tests from here in both engines. No app, no socket, no pasteboard, no network.
(function () {
  const isNode = typeof process !== 'undefined' && process.versions && process.versions.node, fs = isNode ? require('fs') : null;
  const args = isNode ? process.argv.slice(2) : Array.from(globalThis.arguments || [])   /* jsc's, after -- */, out = (s) => (isNode ? console.log(s) : print(s));
  const isRecord = args[0] === 'record', part = args[0] && !isRecord ? { k: Number(args[0].split('/')[0]), n: Number(args[0].split('/')[1]) } : null;
  const names = [['./rule-tests.mjs', 'ruleTests'], ['./plan-tests.mjs', 'planTests'], ['./check-tests.mjs', 'checkTests'], ['./place-tests.mjs', 'placeTests']];
  Promise.all([import('../lib/util.mjs'), ...names.map(([file]) => import(file))]).then(async ([{ TOOL_DIR }, ...modules]) => {
    const read = (name) => (isNode ? fs.readFileSync(TOOL_DIR + '/' + name, 'utf8') : readFile(TOOL_DIR + '/' + name)), json = (name) => JSON.parse(read(name));
    let defined = 0, passed = 0, failed = 0;
    const ctx = {
      read, KINDS: json('test/fixtures/kinds.json'), LOOKS: json('looks.json'), list: isNode ? (dir) => fs.readdirSync(TOOL_DIR + '/' + dir).sort() : null,
      record: isRecord ? (name, value) => fs.writeFileSync(TOOL_DIR + '/' + name, JSON.stringify(value, null, 1) + '\n') : null,
      /** A test of the part that runs: every Nth from the Kth, so the parts side by side are all of them. */
      async test(name, body) {
        if (defined++ % (part ? part.n : 1) !== (part ? part.k : 0)) return;
        const start = Date.now();
        try { await body(); passed++; out(`ok   ${name} (${Date.now() - start} ms)`); } catch (e) { failed++; out(`FAIL ${name}: ${e && e.message ? e.message : e}`); }
      },
      assert(holds, message) { if (!holds) throw new Error(message || 'assertion failed'); },
      eq(a, b, message) { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${message || 'not equal'}: ${JSON.stringify(a)} vs ${JSON.stringify(b)}`); },
    };
    for (const [i, m] of modules.entries()) await m[names[i][1]](ctx);
    if (part) out(`part ${part.k} of ${part.n}: ${passed + failed} of ${defined} tests`);
    out(`${passed} passed, ${failed} failed`);
    if (failed) throw new Error('tests failed');
  }).catch((e) => { out('ERROR ' + (e && e.stack ? e.stack : e)); setTimeout(() => { throw e; }, 0); });
})();
