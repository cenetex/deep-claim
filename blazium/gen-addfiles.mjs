#!/usr/bin/env node
// Scans a Blazium Web export directory and writes addfiles.yml listing every exported file.
// Zero external dependencies (Node 24+).

import fs from "node:fs";
import path from "node:path";

function parseArgs(argv) {
  const opts = {
    dir: "dist/blazium/web",
    out: "",
    version: process.env.DEEP_CLAIM_VERSION || "0.1.0",
    title: "",
    description:
      "Procedural dwarf mining simulator with competitive pot, bid, and claim mechanics for 1 to 4 players.",
    channel: process.env.BLAZIUM_CHANNEL || "stable",
    webEngine: process.env.BLAZIUM_WEB_ENGINE || "blazium",
    webVersion: process.env.BLAZIUM_WEB_VERSION || process.env.BLAZIUM_INSTALLED_VERSION || "0.6.927",
    webVariant: process.env.BLAZIUM_WEB_VARIANT || "web_nothreads",
    omitDescription: false,
  };

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    const next = () => {
      if (i + 1 >= argv.length) {
        throw new Error(`Missing value for ${arg}`);
      }
      i += 1;
      return argv[i];
    };

    switch (arg) {
      case "--dir":
        opts.dir = next();
        break;
      case "--out":
        opts.out = next();
        break;
      case "--version":
        opts.version = next();
        break;
      case "--title":
        opts.title = next();
        break;
      case "--description":
        opts.description = next();
        break;
      case "--omit-description":
        opts.omitDescription = true;
        break;
      case "--channel":
        opts.channel = next();
        break;
      case "--web-engine":
        opts.webEngine = next();
        break;
      case "--web-version":
        opts.webVersion = next();
        break;
      case "--web-variant":
        opts.webVariant = next();
        break;
      case "-h":
      case "--help":
        console.log(
          "Usage: node blazium/gen-addfiles.mjs [--dir dist/blazium/web] [--out <path>] [--version 0.1.0] [--title \"Deep Claim 0.1.0\"] [--channel stable] [--web-engine web] [--web-version 1] [--web-variant custom] [--omit-description]"
        );
        process.exit(0);
      default:
        throw new Error(`Unknown option: ${arg}`);
    }
  }

  opts.version = opts.version.replace(/^v/, "").trim();
  if (!opts.version || /[\r\n]/.test(opts.version)) {
    throw new Error(`Invalid version: ${JSON.stringify(opts.version)}`);
  }
  if (!opts.title) {
    opts.title = `Deep Claim ${opts.version}`;
  }
  if (!opts.out) {
    opts.out = path.join(opts.dir, "addfiles.yml");
  }
  return opts;
}

function collectFiles(rootDir, currentDir = rootDir, found = []) {
  const entries = fs.readdirSync(currentDir, { withFileTypes: true });
  for (const entry of entries) {
    // Skip hidden files (e.g. .DS_Store, .nojekyll) and generated manifest/logs.
    if (entry.name.startsWith(".")) continue;
    const fullPath = path.join(currentDir, entry.name);
    if (entry.isDirectory()) {
      collectFiles(rootDir, fullPath, found);
    } else if (entry.isFile()) {
      const rel = path.relative(rootDir, fullPath).split(path.sep).join("/");
      if (rel === "addfiles.yml" || rel.endsWith(".log")) continue;
      found.push(rel);
    }
  }
  return found;
}

function yamlScalar(value) {
  if (/[\r\n]/.test(value)) {
    throw new Error("YAML scalar values must be single-line");
  }
  return JSON.stringify(value);
}

function yamlPath(relPath) {
  if (/^[A-Za-z0-9._/-]+$/.test(relPath)) {
    return relPath;
  }
  return JSON.stringify(relPath);
}

function sanitizeExportedDocUrls(rootDir, files) {
  // Blazium's addfiles web validator rejects external http(s):// URLs inside uploaded JS/HTML,
  // including Godot/Emscripten license headers and FAQ doc links. Keep attribution intact while
  // removing only the scheme prefix from those non-functional documentation URLs.
  const docUrlPattern =
    /https?:\/\/(?=(?:godotengine\.org|developer\.mozilla\.org|emscripten\.org|blazium\.app|github\.com)\b)/g;

  for (const rel of files) {
    if (!rel.endsWith(".js") && !rel.endsWith(".html")) continue;
    const fullPath = path.join(rootDir, rel);
    const before = fs.readFileSync(fullPath, "utf8");
    const after = before.replace(docUrlPattern, "");
    if (after !== before) {
      fs.writeFileSync(fullPath, after, "utf8");
    }
  }
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  const rootDir = path.resolve(opts.dir);

  if (!fs.existsSync(rootDir) || !fs.statSync(rootDir).isDirectory()) {
    console.error(`FAIL: Export directory does not exist: ${rootDir}`);
    process.exit(1);
  }

  let files = collectFiles(rootDir).sort((a, b) => {
    if (a === "index.html") return -1;
    if (b === "index.html") return 1;
    return a.localeCompare(b);
  });

  if (files.length === 0) {
    console.error(`FAIL: No export files found in ${rootDir}`);
    process.exit(1);
  }

  const isEnginePckPack =
    (opts.webEngine === "blazium" || opts.webEngine === "godot") &&
    (opts.webVariant === "web_nothreads" || opts.webVariant === "web_threads");

  if (isEnginePckPack) {
    // Per docs.blazium.games/docs/web-player.md:
    // "A Godot or Blazium web_nothreads pack is one .pck."
    const pckFiles = files.filter((f) => f.endsWith(".pck"));
    if (pckFiles.length === 0) {
      console.error(`FAIL: Export directory ${rootDir} is missing a .pck file for ${opts.webEngine}/${opts.webVariant}`);
      process.exit(1);
    }
    files = [pckFiles[0]];
  } else {
    if (!files.includes("index.html")) {
      console.error(`FAIL: Export directory ${rootDir} is missing index.html`);
      process.exit(1);
    }
    sanitizeExportedDocUrls(rootDir, files);
  }

  const lines = [
    "version: v1",
    "spec: addfiles",
    "asset:",
    `  title: ${yamlScalar(opts.title)}`,
    "  type: game",
  ];

  if (!opts.omitDescription && opts.description) {
    lines.push(`  description: ${yamlScalar(opts.description)}`);
  }

  lines.push(
    `  version: ${opts.version}`,
    "  os: web",
    "  arch: wasm32",
    `  channel: ${opts.channel}`,
    `  web_engine: ${opts.webEngine}`,
    `  web_version: ${yamlScalar(String(opts.webVersion))}`,
    `  web_variant: ${opts.webVariant}`,
    "  files:",
    ...files.map((f) => `    - file: ${yamlPath(f)}`),
    ""
  );

  const outPath = path.resolve(opts.out);
  fs.mkdirSync(path.dirname(outPath), { recursive: true });
  fs.writeFileSync(outPath, lines.join("\n"), "utf8");
  console.log(`ok: wrote ${outPath} (version ${opts.version}, ${files.length} files)`);
}

main();
