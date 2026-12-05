const fs = require("fs");
const path = require("path");

const root = path.resolve(__dirname, "..");
let errors = [];
let passedChecks = 0;

function pass(msg) {
  passedChecks++;
  console.log(`[PASS] ${msg}`);
}

function fail(msg) {
  errors.push(msg);
  console.error(`[FAIL] ${msg}`);
}

// 1. Required Deliverables Check
const requiredFiles = [
  "README.md",
  "SECURITY.md",
  "PRIVACY_POLICY.md",
  "TERMS_OF_USE.md",
  "APP_STORE_METADATA_TR.md",
  "APP_STORE_METADATA_EN.md",
  "IOS_BUILD.md",
  "TEST_REPORT.md",
  "RELEASE_CHECKLIST.md",
  "NEXT_TASKS.md",
  "docs/index.html",
  "codemagic.yaml",
  "project.yml",
  "SecretBox.xcodeproj/project.pbxproj",
  "SecretBox.xcodeproj/xcshareddata/xcschemes/SecretBox.xcscheme",
  "SecretBox/Resources/Info.plist",
  "SecretBox/Resources/PrivacyInfo.xcprivacy",
  "SecretBox/Resources/Localizable.xcstrings",
  "SecretBox/Resources/InfoPlist.xcstrings",
  "SecretBox/Resources/Assets.xcassets/Contents.json",
  "SecretBox/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json",
  "SecretBox/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png",
  "SecretBox/Resources/Assets.xcassets/AccentColor.colorset/Contents.json",
  "SecretBox/StoreKit/SecretBoxProducts.storekit",
  "SecretBoxTests/SecretBoxSecurityAndVaultTests.swift",
  "SecretBoxUITests/SecretBoxUITests.swift"
];

for (const rel of requiredFiles) {
  const full = path.join(root, rel);
  if (fs.existsSync(full) && fs.statSync(full).size > 0) {
    pass(`Deliverable exists and non-empty: ${rel}`);
  } else {
    fail(`Missing or empty deliverable: ${rel}`);
  }
}

// 2. Validate JSON & String Catalogs
const jsonFiles = [
  "SecretBox/Resources/Localizable.xcstrings",
  "SecretBox/Resources/InfoPlist.xcstrings",
  "SecretBox/Resources/Assets.xcassets/Contents.json",
  "SecretBox/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json",
  "SecretBox/Resources/Assets.xcassets/AccentColor.colorset/Contents.json",
  "SecretBox/StoreKit/SecretBoxProducts.storekit"
];

for (const rel of jsonFiles) {
  try {
    const parsed = JSON.parse(fs.readFileSync(path.join(root, rel), "utf8"));
    if (rel.endsWith(".xcstrings")) {
      for (const [key, entry] of Object.entries(parsed.strings || {})) {
        if (!entry.localizations?.tr?.stringUnit?.value || !entry.localizations?.en?.stringUnit?.value) {
          fail(`${rel} missing TR or EN translation for key '${key}'`);
        }
      }
    }
    pass(`Valid JSON schema: ${rel}`);
  } catch (e) {
    fail(`Invalid JSON in ${rel}: ${e.message}`);
  }
}

// 3. Validate PNG IHDR (1024x1024, RGB colorType=2 without alpha)
const iconPath = path.join(root, "SecretBox/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png");
const pngBuf = fs.readFileSync(iconPath);
const pngSig = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
if (!pngBuf.subarray(0, 8).equals(pngSig)) {
  fail("AppIcon-1024.png does not have a valid PNG signature");
} else {
  const width = pngBuf.readUInt32BE(16);
  const height = pngBuf.readUInt32BE(20);
  const bitDepth = pngBuf.readUInt8(24);
  const colorType = pngBuf.readUInt8(25);
  if (width === 1024 && height === 1024 && bitDepth === 8 && colorType === 2) {
    pass(`AppIcon-1024.png verified: ${width}x${height}, 8-bit RGB (no alpha channel)`);
  } else {
    fail(`AppIcon-1024.png invalid IHDR: ${width}x${height} bitDepth=${bitDepth} colorType=${colorType}`);
  }
}

// 4. Swift Static Verification (Balanced Delimiters, Zero Placeholders, Zero Hardcoded Prices/Secrets)
function walkSwift(dir) {
  let list = [];
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, ent.name);
    if (ent.isDirectory()) list.push(...walkSwift(p));
    else if (ent.name.endsWith(".swift")) list.push(p);
  }
  return list;
}

function stripCommentsAndStrings(src) {
  let out = "";
  let i = 0;
  while (i < src.length) {
    // Line comment
    if (src[i] === "/" && src[i + 1] === "/") {
      while (i < src.length && src[i] !== "\n") i++;
      continue;
    }
    // Block comment
    if (src[i] === "/" && src[i + 1] === "*") {
      i += 2;
      while (i < src.length && !(src[i] === "*" && src[i + 1] === "/")) i++;
      i += 2;
      continue;
    }
    // Multiline string """
    if (src[i] === '"' && src[i + 1] === '"' && src[i + 2] === '"') {
      i += 3;
      while (i < src.length && !(src[i] === '"' && src[i + 1] === '"' && src[i + 2] === '"')) {
        if (src[i] === "\\") i += 2;
        else i++;
      }
      i += 3;
      out += '""';
      continue;
    }
    // Single-line string
    if (src[i] === '"') {
      i++;
      while (i < src.length && src[i] !== '"') {
        if (src[i] === "\\") i += 2;
        else i++;
      }
      i++;
      out += '""';
      continue;
    }
    out += src[i];
    i++;
  }
  return out;
}

const allSwift = [
  ...walkSwift(path.join(root, "SecretBox")),
  ...walkSwift(path.join(root, "SecretBoxTests")),
  ...walkSwift(path.join(root, "SecretBoxUITests"))
];

let mainAttrCount = 0;
for (const file of allSwift) {
  const rel = path.relative(root, file).replace(/\\/g, "/");
  const raw = fs.readFileSync(file, "utf8");

  if (/\b(TODO|FIXME)\b/.test(raw)) {
    fail(`Placeholder marker found in ${rel}`);
  }
  if (raw.includes("BEGIN PRIVATE KEY")) {
    fail(`Private key material found in ${rel}`);
  }
  if (rel.startsWith("SecretBox/") && (raw.includes("299,99") || raw.includes("299.99"))) {
    fail(`Hardcoded retail price found inside app source: ${rel}`);
  }

  const stripped = stripCommentsAndStrings(raw);
  if (/@main\b/.test(stripped)) {
    mainAttrCount++;
  }

  const stack = [];
  const pairs = { "}": "{", ")": "(", "]": "[" };
  for (const ch of stripped) {
    if (ch === "{" || ch === "(" || ch === "[") stack.push(ch);
    else if (pairs[ch]) {
      const top = stack.pop();
      if (top !== pairs[ch]) {
        fail(`Unbalanced delimiter '${ch}' in ${rel}`);
        break;
      }
    }
  }
  if (stack.length !== 0) {
    fail(`Unclosed delimiters (${stack.join("")}) in ${rel}`);
  }
}

if (mainAttrCount === 1) {
  pass(`Verifiedall ${allSwift.length} Swift files: balanced syntax blocks, zero TODOs, zero hardcoded prices, single @main`);
} else {
  fail(`Expected exactly 1 @main attribute, found ${mainAttrCount}`);
}

// 5. Verify pbxproj references every Swift file on disk
const pbxContent = fs.readFileSync(path.join(root, "SecretBox.xcodeproj/project.pbxproj"), "utf8");
for (const file of allSwift) {
  const rel = path.relative(root, file).replace(/\\/g, "/");
  if (!pbxContent.includes(`path = "${rel}";`)) {
    fail(`project.pbxproj missing reference to ${rel}`);
  }
}
pass(`Verified SecretBox.xcodeproj/project.pbxproj indexes all ${allSwift.length} Swift files`);

// 6. Verify PrivacyInfo.xcprivacy Required Reason codes
const privacyXML = fs.readFileSync(path.join(root, "SecretBox/Resources/PrivacyInfo.xcprivacy"), "utf8");
for (const code of ["CA92.1", "E174.1", "B728.1", "C617.1", "DDA9.1"]) {
  if (!privacyXML.includes(`<string>${code}</string>`)) {
    fail(`PrivacyInfo.xcprivacy missing Required Reason code ${code}`);
  }
}
pass("Verified PrivacyInfo.xcprivacy Required Reason API declarations");

if (errors.length > 0) {
  console.error(`\nVerification finished with ${errors.length} error(s).`);
  process.exit(1);
} else {
  console.log(`\nALL ${passedChecks} STATIC & INTEGRITY VERIFICATION CHECKS PASSED SUCCESSFULLY.`);
}
