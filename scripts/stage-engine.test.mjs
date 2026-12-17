import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { expandZipWithPowerShell, stageEngine } from "./stage-engine.mjs";

const SCRIPTS_DIR = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(SCRIPTS_DIR, "..");

function makeTempDir(prefix) {
  return fs.mkdtempSync(path.join(os.tmpdir(), prefix));
}

function sha256File(filePath) {
  const hash = crypto.createHash("sha256");
  hash.update(fs.readFileSync(filePath));
  return hash.digest("hex");
}

function createTarGzFixture(workDir, wrapperName, files) {
  const srcRoot = path.join(workDir, `src-${crypto.randomUUID()}`);
  const baseDir = wrapperName ? path.join(srcRoot, wrapperName) : srcRoot;
  fs.mkdirSync(baseDir, { recursive: true });
  for (const [relPath, content] of Object.entries(files)) {
    const fullPath = path.join(baseDir, relPath);
    fs.mkdirSync(path.dirname(fullPath), { recursive: true });
    fs.writeFileSync(fullPath, content);
    fs.chmodSync(fullPath, 0o644);
  }
  const archivePath = path.join(workDir, `fixture-${crypto.randomUUID()}.tar.gz`);
  const entries = fs.readdirSync(srcRoot);
  execFileSync("tar", ["-czf", archivePath, "-C", srcRoot, ...entries]);
  return {
    archivePath,
    sha256: sha256File(archivePath),
  };
}

function createZipFixture(workDir, wrapperName, files) {
  const srcRoot = path.join(workDir, `src-${crypto.randomUUID()}`);
  const baseDir = wrapperName ? path.join(srcRoot, wrapperName) : srcRoot;
  fs.mkdirSync(baseDir, { recursive: true });
  for (const [relPath, content] of Object.entries(files)) {
    const fullPath = path.join(baseDir, relPath);
    fs.mkdirSync(path.dirname(fullPath), { recursive: true });
    fs.writeFileSync(fullPath, content);
  }
  const archivePath = path.join(workDir, `fixture-${crypto.randomUUID()}.zip`);
  const entries = fs.readdirSync(srcRoot);
  if (process.platform === "win32") {
    execFileSync("tar", ["-a", "-cf", archivePath, "-C", srcRoot, ...entries]);
  } else {
    execFileSync("zip", ["-rq", archivePath, ...entries], { cwd: srcRoot });
  }
  return {
    archivePath,
    sha256: sha256File(archivePath),
  };
}

function localFixtureDownloader(fixtureMap) {
  return async (url, destPath) => {
    const sourcePath = fixtureMap[url];
    if (!sourcePath) {
      throw new Error(`Unexpected download URL in test: ${url}`);
    }
    fs.copyFileSync(sourcePath, destPath);
  };
}

function writeManifest(dir, manifest) {
  const manifestPath = path.join(dir, "engine-manifest.json");
  fs.writeFileSync(manifestPath, JSON.stringify(manifest, null, 2));
  return manifestPath;
}

test("placeholder mode creates target folder, marker, and THIRD_PARTY_LICENSES.txt without downloading", async () => {
  const workDir = makeTempDir("mirandro-stage-placeholder-");
  try {
    const outDir = path.join(workDir, "out");
    const manifestPath = writeManifest(workDir, {
      scrcpyVersion: "5.1",
      upstreamUrl: "https://github.com/Genymobile/scrcpy/releases/tag/v5.1",
      licenseNotice:
        "Apache-2.0 attribution for Genymobile/scrcpy and Android Platform-Tools.",
      targets: {
        "linux-x64": {
          url: "https://example.invalid/scrcpy-linux.tar.gz",
          sha256: "a".repeat(64),
          archiveType: "tar.gz",
          requiredFiles: ["scrcpy", "scrcpy-server", "adb"],
        },
      },
    });

    let downloaderCalled = false;
    await stageEngine({
      target: "linux-x64",
      placeholder: true,
      outDir,
      manifestPath,
      downloadArchive: async () => {
        downloaderCalled = true;
        throw new Error("Downloader must not be called in placeholder mode");
      },
    });

    assert.equal(downloaderCalled, false);
    const targetDir = path.join(outDir, "linux-x64");
    assert.equal(fs.existsSync(targetDir), true);
    assert.equal(fs.existsSync(path.join(targetDir, ".placeholder")), true);

    const licensePath = path.join(outDir, "THIRD_PARTY_LICENSES.txt");
    assert.equal(fs.existsSync(licensePath), true);
    const licenseText = fs.readFileSync(licensePath, "utf8");
    assert.match(licenseText, /5\.1/);
    assert.match(licenseText, /Genymobile\/scrcpy/);
    assert.match(licenseText, /Android/i);
    assert.match(licenseText, /Apache-2\.0|Apache License, Version 2\.0/);
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
});

test("full staging extracts valid tar.gz fixture, strips wrapper folder, sets executable permissions, and writes licenses", async () => {
  const workDir = makeTempDir("mirandro-stage-valid-targz-");
  try {
    const outDir = path.join(workDir, "out");
    const fixture = createTarGzFixture(workDir, "scrcpy-linux-x86_64-v5.1", {
      scrcpy: "#!/bin/sh\necho scrcpy\n",
      "scrcpy-server": "server-bytes",
      adb: "#!/bin/sh\necho adb\n",
      "icon.png": "png-bytes",
    });

    const url = "https://example.invalid/scrcpy-linux-x86_64-v5.1.tar.gz";
    const manifestPath = writeManifest(workDir, {
      scrcpyVersion: "5.1",
      upstreamUrl: "https://github.com/Genymobile/scrcpy/releases/tag/v5.1",
      licenseNotice:
        "Apache-2.0 attribution for Genymobile/scrcpy and Android Platform-Tools.",
      targets: {
        "linux-x64": {
          url,
          sha256: fixture.sha256.toUpperCase(),
          archiveType: "tar.gz",
          requiredFiles: ["scrcpy", "scrcpy-server", "adb"],
        },
      },
    });

    await stageEngine({
      target: "linux-x64",
      outDir,
      manifestPath,
      downloadArchive: localFixtureDownloader({ [url]: fixture.archivePath }),
    });

    const targetDir = path.join(outDir, "linux-x64");
    assert.equal(fs.existsSync(path.join(targetDir, "scrcpy-linux-x86_64-v5.1")), false);
    assert.equal(fs.existsSync(path.join(targetDir, "scrcpy")), true);
    assert.equal(fs.existsSync(path.join(targetDir, "scrcpy-server")), true);
    assert.equal(fs.existsSync(path.join(targetDir, "adb")), true);
    assert.equal(fs.existsSync(path.join(targetDir, "icon.png")), true);

    if (process.platform !== "win32") {
      const scrcpyMode = fs.statSync(path.join(targetDir, "scrcpy")).mode & 0o777;
      const adbMode = fs.statSync(path.join(targetDir, "adb")).mode & 0o777;
      assert.equal(scrcpyMode & 0o111, 0o111);
      assert.equal(adbMode & 0o111, 0o111);
    }

    const licenseText = fs.readFileSync(
      path.join(outDir, "THIRD_PARTY_LICENSES.txt"),
      "utf8",
    );
    assert.match(licenseText, /5\.1/);
    assert.match(licenseText, /https:\/\/github\.com\/Genymobile\/scrcpy/);
    assert.match(licenseText, /Apache-2\.0|Apache License, Version 2\.0/);
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
});

test("full staging extracts valid zip fixture and strips wrapper folder for windows-x64", async () => {
  const workDir = makeTempDir("mirandro-stage-valid-zip-");
  try {
    const outDir = path.join(workDir, "out");
    const fixture = createZipFixture(workDir, "scrcpy-win64-v5.1", {
      "scrcpy.exe": "mz-scrcpy",
      "scrcpy-server": "server-bytes",
      "adb.exe": "mz-adb",
      "AdbWinApi.dll": "dll-1",
      "AdbWinUsbApi.dll": "dll-2",
    });

    const url = "https://example.invalid/scrcpy-win64-v5.1.zip";
    const manifestPath = writeManifest(workDir, {
      scrcpyVersion: "5.1",
      upstreamUrl: "https://github.com/Genymobile/scrcpy/releases/tag/v5.1",
      licenseNotice:
        "Apache-2.0 attribution for Genymobile/scrcpy and Android Platform-Tools.",
      targets: {
        "windows-x64": {
          url,
          sha256: fixture.sha256,
          archiveType: "zip",
          requiredFiles: [
            "scrcpy.exe",
            "scrcpy-server",
            "adb.exe",
            "AdbWinApi.dll",
            "AdbWinUsbApi.dll",
          ],
        },
      },
    });

    await stageEngine({
      target: "windows-x64",
      outDir,
      manifestPath,
      downloadArchive: localFixtureDownloader({ [url]: fixture.archivePath }),
    });

    const targetDir = path.join(outDir, "windows-x64");
    assert.equal(fs.existsSync(path.join(targetDir, "scrcpy-win64-v5.1")), false);
    for (const file of [
      "scrcpy.exe",
      "scrcpy-server",
      "adb.exe",
      "AdbWinApi.dll",
      "AdbWinUsbApi.dll",
    ]) {
      assert.equal(fs.existsSync(path.join(targetDir, file)), true, `Missing ${file}`);
    }
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
});

test("Windows ZIP fallback preserves spaces and PowerShell metacharacters in paths", {
  skip: process.platform !== "win32",
}, () => {
  const workDir = makeTempDir("mirandro & staging-");
  try {
    const { archivePath } = createZipFixture(workDir, null, { "adb.exe": "fixture" });
    const outDir = path.join(workDir, "output $folder");
    expandZipWithPowerShell(archivePath, outDir);
    assert.equal(fs.readFileSync(path.join(outDir, "adb.exe"), "utf8"), "fixture");
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
});

test("SHA-256 mismatch rejects archive with checksum error and leaves no partial staged files", async () => {
  const workDir = makeTempDir("mirandro-stage-bad-sha-");
  try {
    const outDir = path.join(workDir, "out");
    const fixture = createTarGzFixture(workDir, "scrcpy-linux-x86_64-v5.1", {
      scrcpy: "bin",
      "scrcpy-server": "srv",
      adb: "adb",
    });

    const url = "https://example.invalid/scrcpy-linux-corrupt.tar.gz";
    const manifestPath = writeManifest(workDir, {
      scrcpyVersion: "5.1",
      licenseNotice: "Apache-2.0",
      targets: {
        "linux-x64": {
          url,
          sha256: "0".repeat(64),
          archiveType: "tar.gz",
          requiredFiles: ["scrcpy", "scrcpy-server", "adb"],
        },
      },
    });

    await assert.rejects(
      () =>
        stageEngine({
          target: "linux-x64",
          outDir,
          manifestPath,
          downloadArchive: localFixtureDownloader({ [url]: fixture.archivePath }),
        }),
      /SHA-256 checksum mismatch/i,
    );

    assert.equal(fs.existsSync(path.join(outDir, "linux-x64")), false);
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
});

test("missing requiredFiles rejects extracted archive, names missing files, and cleans up partial target directory", async () => {
  const workDir = makeTempDir("mirandro-stage-missing-files-");
  try {
    const outDir = path.join(workDir, "out");
    const fixture = createTarGzFixture(workDir, "scrcpy-linux-x86_64-v5.1", {
      scrcpy: "bin",
    });

    const url = "https://example.invalid/scrcpy-linux-incomplete.tar.gz";
    const manifestPath = writeManifest(workDir, {
      scrcpyVersion: "5.1",
      licenseNotice: "Apache-2.0",
      targets: {
        "linux-x64": {
          url,
          sha256: fixture.sha256,
          archiveType: "tar.gz",
          requiredFiles: ["scrcpy", "scrcpy-server", "adb"],
        },
      },
    });

    await assert.rejects(
      () =>
        stageEngine({
          target: "linux-x64",
          outDir,
          manifestPath,
          downloadArchive: localFixtureDownloader({ [url]: fixture.archivePath }),
        }),
      (err) => {
        assert.match(err.message, /Missing required file/i);
        assert.match(err.message, /scrcpy-server/);
        assert.match(err.message, /adb/);
        return true;
      },
    );

    assert.equal(fs.existsSync(path.join(outDir, "linux-x64")), false);
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
});

test("macos-universal target stages both macos-arm64 and macos-x86_64 subfolders cleanly", async () => {
  const workDir = makeTempDir("mirandro-stage-macos-universal-");
  try {
    const outDir = path.join(workDir, "out");
    const armFixture = createTarGzFixture(workDir, "scrcpy-macos-aarch64-v5.1", {
      scrcpy: "arm64-scrcpy",
      "scrcpy-server": "server-bytes",
      adb: "arm64-adb",
    });
    const x64Fixture = createTarGzFixture(workDir, "scrcpy-macos-x86_64-v5.1", {
      scrcpy: "x64-scrcpy",
      "scrcpy-server": "server-bytes",
      adb: "x64-adb",
    });

    const armUrl = "https://example.invalid/scrcpy-macos-aarch64-v5.1.tar.gz";
    const x64Url = "https://example.invalid/scrcpy-macos-x86_64-v5.1.tar.gz";
    const manifestPath = writeManifest(workDir, {
      scrcpyVersion: "5.1",
      licenseNotice:
        "Apache-2.0 attribution for Genymobile/scrcpy and Android Platform-Tools.",
      targets: {
        "macos-arm64": {
          url: armUrl,
          sha256: armFixture.sha256,
          archiveType: "tar.gz",
          requiredFiles: ["scrcpy", "scrcpy-server", "adb"],
        },
        "macos-x86_64": {
          url: x64Url,
          sha256: x64Fixture.sha256,
          archiveType: "tar.gz",
          requiredFiles: ["scrcpy", "scrcpy-server", "adb"],
        },
      },
    });

    await stageEngine({
      target: "macos-universal",
      outDir,
      manifestPath,
      downloadArchive: localFixtureDownloader({
        [armUrl]: armFixture.archivePath,
        [x64Url]: x64Fixture.archivePath,
      }),
    });

    assert.equal(
      fs.readFileSync(path.join(outDir, "macos-arm64", "scrcpy"), "utf8"),
      "arm64-scrcpy",
    );
    assert.equal(
      fs.readFileSync(path.join(outDir, "macos-x86_64", "scrcpy"), "utf8"),
      "x64-scrcpy",
    );
    assert.equal(fs.existsSync(path.join(outDir, "macos-arm64", "scrcpy-server")), true);
    assert.equal(fs.existsSync(path.join(outDir, "macos-x86_64", "scrcpy-server")), true);
    assert.equal(fs.existsSync(path.join(outDir, "THIRD_PARTY_LICENSES.txt")), true);
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
});

test("real engine-manifest.json has valid schema for all 4 targets", () => {
  const manifestPath = path.join(REPO_ROOT, "engine-manifest.json");
  const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));

  assert.equal(typeof manifest.scrcpyVersion, "string");
  assert.ok(manifest.scrcpyVersion.trim().length > 0);
  assert.equal(typeof manifest.licenseNotice, "string");
  assert.match(manifest.licenseNotice, /Apache/i);
  assert.match(manifest.licenseNotice, /Genymobile\/scrcpy/);

  const expectedTargets = {
    "windows-x64": {
      archiveType: "zip",
      mustInclude: [
        "scrcpy.exe",
        "scrcpy-server",
        "adb.exe",
        "AdbWinApi.dll",
        "AdbWinUsbApi.dll",
      ],
    },
    "macos-arm64": {
      archiveType: "tar.gz",
      mustInclude: ["scrcpy", "scrcpy-server", "adb"],
    },
    "macos-x86_64": {
      archiveType: "tar.gz",
      mustInclude: ["scrcpy", "scrcpy-server", "adb"],
    },
    "linux-x64": {
      archiveType: "tar.gz",
      mustInclude: ["scrcpy", "scrcpy-server", "adb"],
    },
  };

  for (const [targetName, spec] of Object.entries(expectedTargets)) {
    const entry = manifest.targets?.[targetName];
    assert.ok(entry, `Missing target "${targetName}" in engine-manifest.json`);
    assert.match(
      entry.url,
      /^https:\/\/github\.com\/Genymobile\/scrcpy\/releases\/download\//,
      `Invalid URL for ${targetName}`,
    );
    assert.match(
      entry.sha256,
      /^[0-9a-f]{64}$/i,
      `Invalid SHA-256 digest for ${targetName}`,
    );
    assert.equal(entry.archiveType, spec.archiveType);
    assert.ok(
      Array.isArray(entry.requiredFiles) && entry.requiredFiles.length > 0,
      `requiredFiles must be non-empty for ${targetName}`,
    );
    for (const file of spec.mustInclude) {
      assert.ok(
        entry.requiredFiles.includes(file),
        `Expected ${file} in requiredFiles for ${targetName}`,
      );
    }
  }
});

test("CI placeholder CLI stages all targets from a different working directory", () => {
  const workDir = makeTempDir("mirandro-stage-ci-");
  try {
    const outDir = path.join("resources with spaces", "engine");
    execFileSync(process.execPath, [
      path.join(SCRIPTS_DIR, "stage-engine.mjs"),
      "--placeholder",
      "--target",
      "all",
      "--out-dir",
      outDir,
    ], { cwd: workDir });

    const root = path.join(workDir, outDir);
    for (const target of ["windows-x64", "macos-arm64", "macos-x86_64", "linux-x64"]) {
      assert.deepEqual(fs.readdirSync(path.join(root, target)), [".placeholder"]);
    }
    assert.ok(fs.statSync(path.join(root, "THIRD_PARTY_LICENSES.txt")).isFile());
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
});

test("CLI --placeholder --target macos-universal stages both placeholders and license file", () => {
  const workDir = makeTempDir("mirandro-stage-cli-");
  try {
    const outDir = path.join(workDir, "out");
    const scriptPath = path.join(SCRIPTS_DIR, "stage-engine.mjs");
    execFileSync(process.execPath, [
      scriptPath,
      "--placeholder",
      "--target",
      "macos-universal",
      "--out-dir",
      outDir,
    ]);

    assert.equal(fs.existsSync(path.join(outDir, "macos-arm64", ".placeholder")), true);
    assert.equal(fs.existsSync(path.join(outDir, "macos-x86_64", ".placeholder")), true);
    assert.equal(fs.existsSync(path.join(outDir, "THIRD_PARTY_LICENSES.txt")), true);
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
});
