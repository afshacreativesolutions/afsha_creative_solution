// scripts/test-structured-data.mjs
// Verification suite for Product / Service Schema.org JSON-LD generation

import assert from "node:assert";
import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const ts = require("typescript");

const moduleCache = new Map();

function resolveTsFile(specifier, fromDir) {
  const candidates = [];
  if (specifier.startsWith("@/")) {
    const base = path.join(process.cwd(), specifier.slice(2));
    candidates.push(base, `${base}.ts`, `${base}.tsx`, path.join(base, "index.ts"));
  } else if (specifier.startsWith(".")) {
    const base = path.resolve(fromDir, specifier);
    candidates.push(base, `${base}.ts`, `${base}.tsx`, path.join(base, "index.ts"));
  }
  for (const candidate of candidates) {
    try {
      if (fs.statSync(candidate).isFile()) return candidate;
    } catch {
      // continue
    }
  }
  return null;
}

function loadTsModule(filePath) {
  const normalized = path.resolve(filePath);
  if (moduleCache.has(normalized)) return moduleCache.get(normalized).exports;

  const source = fs.readFileSync(normalized, "utf8");
  const { outputText } = ts.transpileModule(source, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2022,
      esModuleInterop: true,
    },
    fileName: normalized,
  });

  const mod = { exports: {} };
  moduleCache.set(normalized, mod);
  const fromDir = path.dirname(normalized);

  const localRequire = (spec) => {
    const resolved = resolveTsFile(spec, fromDir);
    if (resolved) return loadTsModule(resolved);
    return require(spec);
  };

  const fn = new Function("exports", "require", "module", "__filename", "__dirname", outputText);
  fn(mod.exports, localRequire, mod, normalized, fromDir);
  return mod.exports;
}

const { buildProductOrServiceSchema } = loadTsModule("lib/structured-data.ts");

function baseProduct(overrides = {}) {
  return {
    id: "prod-1",
    name: "Modern Iron Main Gate",
    slug: "modern-iron-main-gate",
    category_id: "cat-gates",
    short_description: "Custom modern iron main gate crafted in Moradabad.",
    description: "Heavy-duty mild steel entrance gate tailored to site dimensions.",
    materials: ["Mild Steel", "Wrought Iron"],
    applications: ["Residential Main Entrance"],
    customization_options: ["Custom Size"],
    finish_options: ["Powder Coated Matte Black"],
    specifications: {
      Material: "Mild Steel",
      Size: "Made to Measure",
    },
    care_instructions: null,
    warranty: null,
    is_published: true,
    is_featured: true,
    sort_order: 1,
    seo_title: null,
    seo_description: null,
    focus_keyword: null,
    canonical_url: null,
    image_alt: null,
    category: {
      id: "cat-gates",
      name: "Main Gates",
      slug: "gates",
      description: null,
      sort_order: 1,
      is_active: true,
    },
    images: [],
    ...overrides,
  };
}

let passed = 0;
function test(name, fn) {
  fn();
  console.log(`  ✓ ${name}`);
  passed++;
}

console.log("=================================================");
console.log("  Running Afsha Structured Data Test Suite");
console.log("=================================================\n");

test("1. Product with genuine fixed price emits Product + Offer in INR", () => {
  const schema = buildProductOrServiceSchema({
    product: baseProduct({
      price: 45000,
      availability: "in_stock",
    }),
    canonicalUrl: "https://www.afshacreative.in/products/modern-iron-main-gate",
    ogImageUrl: "https://www.afshacreative.in/products/modern-iron-main-gate/opengraph-image",
  });

  assert.strictEqual(schema["@type"], "Product");
  assert.strictEqual(schema.url, "https://www.afshacreative.in/products/modern-iron-main-gate");
  assert.ok(Array.isArray(schema.image) && schema.image[0].startsWith("https://"));
  assert.strictEqual(schema.offers["@type"], "Offer");
  assert.strictEqual(schema.offers.priceCurrency, "INR");
  assert.strictEqual(schema.offers.price, 45000);
  assert.strictEqual(schema.offers.availability, "https://schema.org/InStock");
  assert.strictEqual(schema.aggregateRating, undefined);
  assert.strictEqual(schema.review, undefined);
});

test("2. Custom quotation product without fixed price emits Service (not invalid Product)", () => {
  const schema = buildProductOrServiceSchema({
    product: baseProduct({
      specifications: {
        Price: "On Request",
        Size: "Made to Measure",
      },
    }),
    canonicalUrl: "https://www.afshacreative.in/products/modern-iron-main-gate",
    ogImageUrl: "https://www.afshacreative.in/products/modern-iron-main-gate/opengraph-image",
  });

  assert.strictEqual(schema["@type"], "Service");
  assert.strictEqual(schema.serviceType, "Custom Main Gates Fabrication");
  assert.strictEqual(schema.provider["@type"], "LocalBusiness");
  assert.strictEqual(schema.offers, undefined);
  assert.strictEqual(schema.aggregateRating, undefined);
  assert.strictEqual(schema.review, undefined);
});

test("3. Range/per-sqft strings are rejected so no invalid Offer price is emitted", () => {
  const schema = buildProductOrServiceSchema({
    product: baseProduct({
      specifications: {
        Price: "₹1,200 - ₹1,800 per sq ft",
      },
    }),
    canonicalUrl: "https://www.afshacreative.in/products/modern-iron-main-gate",
    ogImageUrl: "https://www.afshacreative.in/products/modern-iron-main-gate/opengraph-image",
  });

  assert.strictEqual(schema["@type"], "Service");
  assert.strictEqual(schema.offers, undefined);
});

test("4. Product with authentic aggregateRating & review includes them without fake offers", () => {
  const schema = buildProductOrServiceSchema({
    product: baseProduct({
      rating_value: 4.9,
      review_count: 14,
      reviews: [
        {
          author: "Imran Khan",
          ratingValue: 5,
          reviewBody: "Clean welding and on-time installation in Moradabad.",
          datePublished: "2026-10-12",
        },
      ],
    }),
    canonicalUrl: "https://www.afshacreative.in/products/modern-iron-main-gate",
    ogImageUrl: "https://www.afshacreative.in/products/modern-iron-main-gate/opengraph-image",
  });

  assert.strictEqual(schema["@type"], "Product");
  assert.strictEqual(schema.offers, undefined);
  assert.strictEqual(schema.aggregateRating["@type"], "AggregateRating");
  assert.strictEqual(schema.aggregateRating.ratingValue, 4.9);
  assert.strictEqual(schema.aggregateRating.reviewCount, 14);
  assert.strictEqual(schema.review.length, 1);
  assert.strictEqual(schema.review[0]["@type"], "Review");
});

test("5. Product with missing optional fields handles nulls safely and excludes signed token URLs", () => {
  const schema = buildProductOrServiceSchema({
    product: baseProduct({
      short_description: "",
      description: "",
      seo_description: null,
      category: undefined,
      materials: [],
      specifications: {},
      images: [
        {
          id: "img-1",
          product_id: "prod-1",
          storage_path: "a/b.jpg",
          alt_text: "",
          url: "https://fdrnwbfngmtivfsrdrca.supabase.co/storage/v1/object/sign/product-images/a/b.jpg?token=abc",
          sort_order: 0,
          is_primary: true,
        },
      ],
    }),
    canonicalUrl: "https://www.afshacreative.in/products/modern-iron-main-gate",
    ogImageUrl: "https://www.afshacreative.in/products/modern-iron-main-gate/opengraph-image",
  });

  assert.strictEqual(schema["@type"], "Service");
  assert.ok(schema.description.length > 0);
  assert.deepStrictEqual(schema.image, [
    "https://www.afshacreative.in/products/modern-iron-main-gate/opengraph-image",
  ]);
  assert.strictEqual(schema.category, undefined);
});

console.log(`\n=================================================`);
console.log(`  All ${passed} Structured Data tests passed!`);
console.log(`=================================================\n`);
