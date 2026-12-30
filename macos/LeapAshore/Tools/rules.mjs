import { build } from "esbuild";
import { readFile, writeFile } from "node:fs/promises";
import path from "node:path";
const [web, out] = process.argv.slice(2);
const result = await build({
  stdin: {
    contents: await readFile(new URL("../Desktop/Rules.ts", import.meta.url), "utf8"),
    loader: "ts",
    resolveDir: path.resolve(web),
    sourcefile: "LeapRules.ts",
  },
  format: "iife",
  globalName: "LeapRules",
  platform: "browser",
  bundle: true,
  target: "safari16",
  minify: true,
  write: false,
  define: { "process.env.NODE_ENV": '"production"' },
});
await writeFile(out, result.outputFiles[0].contents);
