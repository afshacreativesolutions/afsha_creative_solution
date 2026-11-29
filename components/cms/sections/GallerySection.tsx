import GalleryLightbox, { type GalleryItem } from "@/components/GalleryLightbox";
import LeadEnquiryForm from "@/components/lead/LeadEnquiryForm";
import { resolveCmsImageSrc } from "@/lib/cms/media";
import { images } from "@/utils/images";
import type { CategoryRecord, ProductRecord } from "@/lib/catalog-types";
import type { GallerySectionContent } from "@/lib/cms/types";

function normalizeGalleryCategorySlug(slug?: string | null): string {
  const normalized = slug?.trim().toLowerCase() ?? "";
  if (!normalized) return "custom-metalwork";
  if (normalized === "main-gates") return "gates";
  return normalized;
}

export default function GallerySection({
  content,
  products = [],
  categories = [],
  whatsappNumber,
}: {
  content: GallerySectionContent;
  products?: ProductRecord[];
  categories?: CategoryRecord[];
  whatsappNumber?: string;
}) {
  const cmsItems: GalleryItem[] = (content.items ?? []).map((item) => ({
    id: item.id,
    title: item.title,
    category: item.category,
    categorySlug: normalizeGalleryCategorySlug(item.categorySlug),
    material: item.material,
    description: item.description,
    image: resolveCmsImageSrc(item.image) ?? images.steel_gate.ssGate13,
    alt: item.image?.alt || item.title,
  }));

  const cmsTitleSet = new Set(cmsItems.map((item) => item.title.toLowerCase()));

  const supabaseGalleryItems: GalleryItem[] =
    content.includeLiveProducts !== false
      ? products
          .filter((product) => !cmsTitleSet.has(product.name.toLowerCase()))
          .flatMap((product) => {
            const validImages = product.images.filter((img) => Boolean(img.url));
            if (validImages.length === 0) return [];

            const categorySlug = normalizeGalleryCategorySlug(product.category?.slug);
            const material = product.materials.join(", ") || "Made to Measure";
            const description = product.short_description || product.description;

            return validImages.map((img, index) => {
              const designNumber = product.images.indexOf(img) + 1;
              return {
                id: `supabase-${product.id}-${img.id || index}`,
                title:
                  validImages.length > 1
                    ? `${product.name} — Design ${String(designNumber).padStart(2, "0")}`
                    : product.name,
                category: product.category?.name || "Architectural Metalwork",
                categorySlug,
                productSlug: product.slug,
                projectUrl: img.id
                  ? `/products/${product.slug}/design/${img.id}`
                  : `/products/${product.slug}`,
                material,
                description,
                image: img.url!,
                alt: img.alt_text || `${product.name} design ${designNumber}`,
              };
            });
          })
      : [];

  const allGalleryItems = [...cmsItems, ...supabaseGalleryItems];

  const itemCategoryNames = new Map<string, string>();
  for (const item of allGalleryItems) {
    if (item.categorySlug && !itemCategoryNames.has(item.categorySlug)) {
      itemCategoryNames.set(item.categorySlug, item.category);
    }
  }

  const configuredFilters = content.filterCategories ?? [];
  const filterMap = new Map<string, string>();
  filterMap.set(
    "all",
    configuredFilters.find((cat) => cat.slug === "all")?.name || "All Works"
  );

  for (const cat of configuredFilters) {
    if (cat.slug === "all") continue;
    const slug = normalizeGalleryCategorySlug(cat.slug);
    if (allGalleryItems.length === 0 || itemCategoryNames.has(slug)) {
      filterMap.set(slug, cat.name);
    }
  }

  for (const cat of categories) {
    const slug = normalizeGalleryCategorySlug(cat.slug);
    if (itemCategoryNames.has(slug) && !filterMap.has(slug)) {
      filterMap.set(slug, cat.name);
    }
  }

  for (const [slug, name] of itemCategoryNames.entries()) {
    if (!filterMap.has(slug)) {
      filterMap.set(slug, name);
    }
  }

  const filterCategories = [...filterMap.entries()].map(([slug, name]) => ({
    slug,
    name,
  }));

  return (
    <section
      id={content.sectionId}
      className="mx-auto max-w-7xl px-4 py-10 sm:px-6 sm:py-16"
    >
      {(content.eyebrow || content.heading || content.description) && (
        <div className="mb-8 max-w-2xl">
          {content.eyebrow && (
            <p className="text-[10px] uppercase tracking-[0.24em] text-textGold">
              {content.eyebrow}
            </p>
          )}
          {content.heading && (
            <h2 className="mt-2 text-2xl font-light text-white sm:text-3xl">
              {content.heading}
            </h2>
          )}
          {content.description && (
            <p className="mt-2 text-sm leading-6 text-white/60">{content.description}</p>
          )}
        </div>
      )}

      <GalleryLightbox
        items={allGalleryItems}
        categories={filterCategories}
        whatsappNumber={whatsappNumber}
      />

      <div id="gallery-enquiry" className="mt-14 scroll-mt-20 border-t border-white/10 pt-12">
        <LeadEnquiryForm
          placement="gallery_page"
          whatsappNumber={whatsappNumber}
          heading="Want a Similar Custom Gate or Railing?"
          subheading="Select your preferred category, share your site city, and optionally attach a photo or sketch."
        />
      </div>
    </section>
  );
}
