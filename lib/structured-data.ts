import type { ProductRecord } from "@/lib/catalog-types";
import {
  absoluteUrl,
  BUSINESS_ADDRESS,
  BUSINESS_PHONE_DISPLAY,
  PRODUCTION_SITE_URL,
  SITE_NAME,
} from "@/lib/site-config";

export type ProductReviewInput = {
  author: string;
  ratingValue: number;
  reviewBody?: string | null;
  datePublished?: string | null;
};

export type ProductCommercialInput = ProductRecord & {
  price?: number | string | null;
  price_currency?: string | null;
  availability?: string | null;
  rating_value?: number | null;
  review_count?: number | null;
  reviews?: ProductReviewInput[] | null;
};

type SchemaAvailability =
  | "https://schema.org/InStock"
  | "https://schema.org/OutOfStock"
  | "https://schema.org/PreOrder"
  | "https://schema.org/MadeToOrder";

const AVAILABILITY_MAP: Record<string, SchemaAvailability> = {
  in_stock: "https://schema.org/InStock",
  instock: "https://schema.org/InStock",
  "in stock": "https://schema.org/InStock",
  out_of_stock: "https://schema.org/OutOfStock",
  outofstock: "https://schema.org/OutOfStock",
  "out of stock": "https://schema.org/OutOfStock",
  preorder: "https://schema.org/PreOrder",
  pre_order: "https://schema.org/PreOrder",
  made_to_order: "https://schema.org/MadeToOrder",
  "made to order": "https://schema.org/MadeToOrder",
};

const PRICE_SPEC_KEYS = new Set(["price", "fixed price", "unit price", "mrp"]);
const AVAILABILITY_SPEC_KEYS = new Set(["availability", "stock status", "inventory"]);

function parsePositivePrice(raw: unknown): number | null {
  if (typeof raw === "number") {
    return Number.isFinite(raw) && raw > 0 ? Number(raw.toFixed(2)) : null;
  }
  if (typeof raw !== "string") return null;

  const trimmed = raw.trim();
  if (!trimmed) return null;
  // Reject ranges (e.g. "1500 - 2500"), per-sqft estimates, or quote-based copy
  if (/[-–—]|quote|request|custom|per\s|sq\.?\s*ft|approx|starting/i.test(trimmed)) {
    return null;
  }

  const normalized = trimmed.replace(/^(?:rs\.?|inr|₹)\s*/i, "").replace(/,/g, "");
  if (!/^\d+(?:\.\d{1,2})?$/.test(normalized)) return null;

  const parsed = Number.parseFloat(normalized);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : null;
}

function normalizeAvailability(raw: unknown): SchemaAvailability | undefined {
  if (typeof raw !== "string") return undefined;
  const trimmed = raw.trim();
  if (!trimmed) return undefined;
  if (trimmed.startsWith("https://schema.org/")) {
    return trimmed as SchemaAvailability;
  }
  return AVAILABILITY_MAP[trimmed.toLowerCase()];
}

function extractGenuineOffer(
  product: ProductCommercialInput,
  canonicalProductUrl: string
): Record<string, unknown> | undefined {
  let price = parsePositivePrice(product.price);

  if (price === null && product.specifications) {
    for (const [key, val] of Object.entries(product.specifications)) {
      if (PRICE_SPEC_KEYS.has(key.trim().toLowerCase())) {
        price = parsePositivePrice(val);
        if (price !== null) break;
      }
    }
  }

  if (price === null) return undefined;

  let availability = normalizeAvailability(product.availability);
  if (!availability && product.specifications) {
    for (const [key, val] of Object.entries(product.specifications)) {
      if (AVAILABILITY_SPEC_KEYS.has(key.trim().toLowerCase())) {
        availability = normalizeAvailability(val);
        if (availability) break;
      }
    }
  }

  const currency =
    typeof product.price_currency === "string" && /^[A-Z]{3}$/.test(product.price_currency.trim())
      ? product.price_currency.trim()
      : "INR";

  return {
    "@type": "Offer",
    url: canonicalProductUrl,
    priceCurrency: currency,
    price,
    ...(availability ? { availability } : {}),
  };
}

function extractGenuineRatingAndReviews(product: ProductCommercialInput): {
  aggregateRating?: Record<string, unknown>;
  review?: Array<Record<string, unknown>>;
} {
  const validReviews = (Array.isArray(product.reviews) ? product.reviews : [])
    .filter(
      (item) =>
        item &&
        typeof item.author === "string" &&
        item.author.trim().length > 0 &&
        typeof item.ratingValue === "number" &&
        Number.isFinite(item.ratingValue) &&
        item.ratingValue >= 1 &&
        item.ratingValue <= 5
    )
    .map((item) => ({
      "@type": "Review",
      author: {
        "@type": "Person",
        name: item.author.trim(),
      },
      reviewRating: {
        "@type": "Rating",
        ratingValue: Number(item.ratingValue.toFixed(1)),
        bestRating: 5,
        worstRating: 1,
      },
      ...(item.reviewBody?.trim() ? { reviewBody: item.reviewBody.trim() } : {}),
      ...(item.datePublished?.trim() ? { datePublished: item.datePublished.trim() } : {}),
    }));

  const hasValidAggregate =
    typeof product.rating_value === "number" &&
    Number.isFinite(product.rating_value) &&
    product.rating_value >= 1 &&
    product.rating_value <= 5 &&
    typeof product.review_count === "number" &&
    Number.isInteger(product.review_count) &&
    product.review_count > 0;

  return {
    ...(hasValidAggregate
      ? {
          aggregateRating: {
            "@type": "AggregateRating",
            ratingValue: Number((product.rating_value as number).toFixed(1)),
            reviewCount: product.review_count,
            bestRating: 5,
            worstRating: 1,
          },
        }
      : {}),
    ...(validReviews.length > 0 ? { review: validReviews } : {}),
  };
}

function collectAbsoluteImages(
  product: ProductCommercialInput,
  fallbackOgImageUrl: string
): string[] {
  const urls = new Set<string>([fallbackOgImageUrl]);
  for (const img of product.images ?? []) {
    if (
      typeof img.url === "string" &&
      img.url.startsWith("https://") &&
      !img.url.includes("token=")
    ) {
      urls.add(img.url);
    } else if (typeof img.url === "string" && img.url.startsWith("/")) {
      urls.add(absoluteUrl(img.url));
    }
  }
  return [...urls];
}

export type BuildProductSchemaOptions = {
  product: ProductCommercialInput;
  canonicalUrl: string;
  ogImageUrl: string;
  displayName?: string;
  description?: string;
  sku?: string;
};

/**
 * Builds valid Schema.org JSON-LD matching the real commercial model in Supabase:
 * - Emits `Product` only when genuine `offers`, `aggregateRating`, or `review` exist.
 * - Otherwise emits `Service` for bespoke, made-to-measure quotation-based fabrication,
 *   avoiding ineligible `Product` snippets in Google Search Console.
 */
export function buildProductOrServiceSchema({
  product,
  canonicalUrl,
  ogImageUrl,
  displayName,
  description,
  sku,
}: BuildProductSchemaOptions): Record<string, unknown> {
  const name = (displayName || product.name || "").trim();
  const resolvedDescription = (
    description ||
    product.seo_description ||
    product.description ||
    product.short_description ||
    `Custom made-to-measure ${name} fabricated by ${SITE_NAME} in Moradabad.`
  ).trim();
  const images = collectAbsoluteImages(product, ogImageUrl);
  const categoryName = product.category?.name?.trim() || undefined;
  const materials = (product.materials ?? []).map((m) => m.trim()).filter(Boolean);

  const offer = extractGenuineOffer(product, canonicalUrl);
  const { aggregateRating, review } = extractGenuineRatingAndReviews(product);

  // Case A / C: Emit Product ONLY when Google's required Product snippet fields exist authentically.
  if (offer || aggregateRating || review) {
    return {
      "@context": "https://schema.org",
      "@type": "Product",
      name,
      description: resolvedDescription,
      image: images,
      url: canonicalUrl,
      ...(sku ? { sku } : {}),
      ...(categoryName ? { category: categoryName } : {}),
      ...(materials.length > 0 ? { material: materials.join(", ") } : {}),
      brand: {
        "@type": "Brand",
        name: SITE_NAME,
      },
      ...(offer ? { offers: offer } : {}),
      ...(aggregateRating ? { aggregateRating } : {}),
      ...(review ? { review } : {}),
    };
  }

  // Case B: Custom quotation-based metal fabrication service (no fixed price or reviews).
  const serviceType = categoryName
    ? `Custom ${categoryName} Fabrication`
    : "Custom Metal Fabrication";

  return {
    "@context": "https://schema.org",
    "@type": "Service",
    "@id": `${canonicalUrl}#service`,
    name,
    serviceType,
    description: resolvedDescription,
    image: images,
    url: canonicalUrl,
    ...(categoryName ? { category: categoryName } : {}),
    provider: {
      "@type": "LocalBusiness",
      name: SITE_NAME,
      url: PRODUCTION_SITE_URL,
      telephone: BUSINESS_PHONE_DISPLAY,
      address: {
        "@type": "PostalAddress",
        ...BUSINESS_ADDRESS,
      },
    },
    areaServed: "Moradabad, Uttar Pradesh, India",
  };
}
