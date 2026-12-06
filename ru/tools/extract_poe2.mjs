// Extracts raw game files (dat tables, stat descriptions) from the PoE2 client via pathofexile-dat (MIT).
// Usage: node extract_poe2.mjs <clientDir> <outDir> [--list]
// Output: <outDir>/<lowercased game path with '/' kept>, e.g. out/data/balance/russian/words.datc64
import fs from 'node:fs/promises';
import path from 'node:path';
import {
  decompressSliceInBundle, decompressedBundleSize, readIndexBundle,
  getDirContent, getRootDirs, FileLoader, BUNDLES_DIR,
} from 'pathofexile-dat/bundles.js';

const [client, outDir, flag] = process.argv.slice(2);
const bundleLoader = {
  cache: new Map(),
  async fetchFile(name) {
    let b = this.cache.get(name);
    if (!b) { b = await fs.readFile(path.join(client, BUNDLES_DIR, name)); this.cache.set(name, b); }
    return b;
  },
  clearBundleCache() { this.cache.clear(); },
};
const loader = await FileLoader.create(bundleLoader);

// Full path listing from the index bundle
const indexBin = await bundleLoader.fetchFile('_.index.bin');
const indexBundle = new Uint8Array(decompressedBundleSize(indexBin));
decompressSliceInBundle(indexBin, 0, indexBundle);
const idx = readIndexBundle(indexBundle);
const reps = new Uint8Array(decompressedBundleSize(idx.pathRepsBundle));
decompressSliceInBundle(idx.pathRepsBundle, 0, reps);
const all = [];
for (const root of getRootDirs(reps, idx.dirsInfo)) {
  const stack = [root];
  while (stack.length) {
    const d = stack.pop();
    const { files, dirs } = getDirContent(d, reps, idx.dirsInfo);
    all.push(...files);
    stack.push(...dirs);
  }
}
const wanted = all.filter(f => /^data\/balance\/(?:russian\/)?[a-z0-9_]+\.datc64$/i.test(f)
  || /^(?:data|metadata)\/statdescriptions\/.+\.(?:csd|txt)$/i.test(f));
if (flag === '--list') { console.log(all.join('\n')); process.exit(0); }
{
  const r = await fetch('https://github.com/poe-tool-dev/dat-schema/releases/download/latest/schema.min.json');
  if (!r.ok) throw new Error('schema download failed');
  await fs.mkdir(outDir, { recursive: true });
  await fs.writeFile(path.join(outDir, 'schema.json'), Buffer.from(await r.arrayBuffer()));
}
console.log(`index: ${all.length} files, extracting ${wanted.length}`);
await fs.mkdir(outDir, { recursive: true });
let n = 0;
for (const f of wanted) {
  const data = await loader.tryGetFileContents(f);
  if (!data) { console.error('missing', f); continue; }
  const dest = path.join(outDir, f.toLowerCase());
  await fs.mkdir(path.dirname(dest), { recursive: true });
  await fs.writeFile(dest, data);
  if (++n % 50 === 0) bundleLoader.clearBundleCache();
}
console.log(`done: ${n} files`);
