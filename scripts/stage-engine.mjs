#!/usr/bin/env node
import { execFileSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { Readable } from "node:stream";
import { pipeline } from "node:stream/promises";
import { fileURLToPath } from "node:url";

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const DEFAULT_MANIFEST_PATH = path.join(REPO_ROOT, "engine-manifest.json");
const DEFAULT_OUT_DIR = path.join(REPO_ROOT, "src-tauri", "vendor-bin", "engine");

export const VALID_TARGETS = [
  "windows-x64",
  "macos-arm64",
  "macos-x86_64",
  "linux-x64",
];

export function resolveTargets(target) {
  if (!target) {
    throw new Error(
      `Missing --target. Expected one of: ${[...VALID_TARGETS, "macos-universal", "all"].join(", ")}`,
    );
  }
  if (target === "all") {
    return [...VALID_TARGETS];
  }
  if (target === "macos-universal") {
    return ["macos-arm64", "macos-x86_64"];
  }
  if (VALID_TARGETS.includes(target)) {
    return [target];
  }
  throw new Error(
    `Unknown target "${target}". Expected one of: ${[...VALID_TARGETS, "macos-universal", "all"].join(", ")}`,
  );
}

export function loadManifest(manifestPath = DEFAULT_MANIFEST_PATH) {
  const raw = fs.readFileSync(manifestPath, "utf8");
  return JSON.parse(raw);
}

export function formatThirdPartyLicenses(manifest) {
  const version = manifest.scrcpyVersion ?? "unknown";
  const upstreamUrl =
    manifest.upstreamUrl ??
    `https://github.com/Genymobile/scrcpy/releases/tag/v${version}`;
  const notice =
    manifest.licenseNotice ??
    "Licensed under the Apache License, Version 2.0 (https://www.apache.org/licenses/LICENSE-2.0).";

  return [
    "THIRD-PARTY SOFTWARE LICENSES",
    "=============================",
    "",
    `Bundled scrcpy version: v${version}`,
    `Upstream release: ${upstreamUrl}`,
    "",
    notice,
    "",
    "Components:",
    "1. Genymobile/scrcpy (https://github.com/Genymobile/scrcpy)",
    "   License: Apache License, Version 2.0 (Apache-2.0)",
    "",
    "2. Android SDK Platform-Tools (adb)",
    "   https://developer.android.com/tools/releases/platform-tools",
    "   License: Apache License, Version 2.0 (Apache-2.0)",
    "",
  ].join("\n");
}

function writeThirdPartyLicenses(outDir, manifest) {
  fs.mkdirSync(outDir, { recursive: true });
  const licensePath = path.join(outDir, "THIRD_PARTY_LICENSES.txt");
  fs.writeFileSync(licensePath, formatThirdPartyLicenses(manifest), "utf8");
}

export async function defaultDownloadArchive(url, destPath) {
  const response = await fetch(url, { redirect: "follow" });
  if (!response.ok || !response.body) {
    throw new Error(
      `Failed to download ${url}: HTTP ${response.status} ${response.statusText}`,
    );
  }
  await pipeline(Readable.fromWeb(response.body), fs.createWriteStream(destPath));
}

export function computeSha256(filePath) {
  const hash = crypto.createHash("sha256");
  hash.update(fs.readFileSync(filePath));
  return hash.digest("hex");
}

export function expandZipWithPowerShell(archivePath, extractDir) {
  // PowerShell parses everything after -Command as code. Keep paths out of it.
  execFileSync(
    "powershell.exe",
    [
      "-NoProfile",
      "-NonInteractive",
      "-Command",
      // Windows PowerShell's .NET Framework lacks the overwrite overload used by Expand-Archive.
      "$ErrorActionPreference = 'Stop'; Add-Type -AssemblyName System.IO.Compression.FileSystem; " +
        "[System.IO.Compression.ZipFile]::ExtractToDirectory($env:MIRANDRO_ZIP, $env:MIRANDRO_DEST)",
    ],
    {
      windowsHide: true,
      env: { ...process.env, MIRANDRO_ZIP: archivePath, MIRANDRO_DEST: extractDir },
    },
  );
}

function extractArchive(archivePath, archiveType, extractDir) {
  fs.mkdirSync(extractDir, { recursive: true });
  if (archiveType === "tar.gz") {
    execFileSync("tar", ["-xzf", archivePath, "-C", extractDir]);
    return;
  }
  if (archiveType === "zip") {
    if (process.platform === "win32") {
      try {
        execFileSync("tar", ["-xf", archivePath, "-C", extractDir], { windowsHide: true });
      } catch {
        // Discard any partial tar output before extracting without overwrite support.
        fs.rmSync(extractDir, { recursive: true, force: true });
        expandZipWithPowerShell(archivePath, extractDir);
      }
      return;
    }
    execFileSync("unzip", ["-oq", archivePath, "-d", extractDir]);
    return;
  }
  throw new Error(`Unsupported archiveType "${archiveType}"`);
}

function resolvePayloadRoot(extractDir) {
  const entries = fs
    .readdirSync(extractDir, { withFileTypes: true })
    .filter((entry) => entry.name !== "__MACOSX");
  if (entries.length === 1 && entries[0].isDirectory()) {
    return path.join(extractDir, entries[0].name);
  }
  return extractDir;
}

function ensurePosixExecutables(targetDir) {
  if (process.platform === "win32") {
    return;
  }
  for (const bin of ["scrcpy", "adb"]) {
    const binPath = path.join(targetDir, bin);
    if (fs.existsSync(binPath) && fs.statSync(binPath).isFile()) {
      fs.chmodSync(binPath, 0o755);
    }
  }
}

export async function stageEngine(options = {}) {
  const {
    target,
    placeholder = false,
    ifMissing = false,
    outDir = DEFAULT_OUT_DIR,
    manifestPath = DEFAULT_MANIFEST_PATH,
    downloadArchive = defaultDownloadArchive,
  } = options;

  if (ifMissing && fs.existsSync(outDir) && fs.readdirSync(outDir).length > 0) {
    return;
  }

  const targets = resolveTargets(target);
  const manifest = loadManifest(manifestPath);

  fs.mkdirSync(outDir, { recursive: true });

  for (const t of targets) {
    const targetConfig = manifest.targets?.[t];
    if (!targetConfig) {
      throw new Error(`Target "${t}" is not defined in manifest: ${manifestPath}`);
    }

    const targetDir = path.join(outDir, t);
    if (placeholder) {
      fs.mkdirSync(targetDir, { recursive: true });
      fs.writeFileSync(
        path.join(targetDir, ".placeholder"),
        `Mirandro placeholder engine directory for ${t} (scrcpy v${manifest.scrcpyVersion}).\n`,
        "utf8",
      );
      continue;
    }

    const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), `mirandro-stage-${t}-`));
    try {
      const archiveExt = targetConfig.archiveType === "zip" ? ".zip" : ".tar.gz";
      const archivePath = path.join(tempDir, `${t}${archiveExt}`);
      await downloadArchive(targetConfig.url, archivePath);

      const expectedSha = String(targetConfig.sha256 ?? "").toLowerCase();
      const actualSha = computeSha256(archivePath).toLowerCase();
      if (!expectedSha || actualSha !== expectedSha) {
        fs.rmSync(targetDir, { recursive: true, force: true });
        throw new Error(
          `SHA-256 checksum mismatch for ${t}: expected ${expectedSha || "<empty>"}, got ${actualSha}`,
        );
      }

      const extractDir = path.join(tempDir, "extract");
      extractArchive(archivePath, targetConfig.archiveType, extractDir);

      const payloadRoot = resolvePayloadRoot(extractDir);
      fs.rmSync(targetDir, { recursive: true, force: true });
      fs.mkdirSync(targetDir, { recursive: true });
      fs.cpSync(payloadRoot, targetDir, { recursive: true });

      const requiredFiles = Array.isArray(targetConfig.requiredFiles)
        ? targetConfig.requiredFiles
        : [];
      const missingFiles = requiredFiles.filter((relFile) => {
        const candidate = path.join(targetDir, relFile);
        return !fs.existsSync(candidate) || !fs.statSync(candidate).isFile();
      });
      if (missingFiles.length > 0) {
        fs.rmSync(targetDir, { recursive: true, force: true });
        throw new Error(
          `Missing required file(s) for ${t}: ${missingFiles.join(", ")}`,
        );
      }

      ensurePosixExecutables(targetDir);
    } finally {
      fs.rmSync(tempDir, { recursive: true, force: true });
    }
  }

  writeThirdPartyLicenses(outDir, manifest);
}

export function parseCliArgs(argv) {
  const parsed = {
    placeholder: false,
    ifMissing: false,
    target: undefined,
    outDir: DEFAULT_OUT_DIR,
    manifestPath: DEFAULT_MANIFEST_PATH,
    help: false,
  };

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--placeholder") {
      parsed.placeholder = true;
    } else if (arg === "--if-missing") {
      parsed.ifMissing = true;
    } else if (arg === "--help" || arg === "-h") {
      parsed.help = true;
    } else if (arg === "--target") {
      parsed.target = argv[++i];
    } else if (arg.startsWith("--target=")) {
      parsed.target = arg.slice("--target=".length);
    } else if (arg === "--out-dir") {
      parsed.outDir = path.resolve(argv[++i] ?? "");
    } else if (arg.startsWith("--out-dir=")) {
      parsed.outDir = path.resolve(arg.slice("--out-dir=".length));
    } else if (arg === "--manifest") {
      parsed.manifestPath = path.resolve(argv[++i] ?? "");
    } else if (arg.startsWith("--manifest=")) {
      parsed.manifestPath = path.resolve(arg.slice("--manifest=".length));
    } else {
      throw new Error(`Unknown CLI argument: ${arg}`);
    }
  }

  return parsed;
}

const isDirectExecution =
  process.argv[1] &&
  path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url));

if (isDirectExecution) {
  try {
    const cli = parseCliArgs(process.argv.slice(2));
    if (cli.help) {
      console.log(
        [
          "Usage: node scripts/stage-engine.mjs --target <target> [options]",
          "",
          "Targets: windows-x64 | macos-arm64 | macos-x86_64 | linux-x64 | macos-universal | all",
          "Options:",
          "  --placeholder        Create lightweight placeholder folders without downloading",
          "  --if-missing         Skip staging if the output directory already has contents",
          "  --out-dir <path>     Output directory (default: src-tauri/vendor-bin/engine)",
          "  --manifest <path>    Manifest JSON path (default: engine-manifest.json)",
          "  -h, --help           Show this help text",
        ].join("\n"),
      );
      process.exit(0);
    }

    await stageEngine(cli);
  } catch (err) {
    console.error(`[stage-engine] ${err instanceof Error ? err.message : String(err)}`);
    process.exit(1);
  }
}
