import { ImageResponse } from "next/og";
import type { ReactElement } from "react";
import { loadSharp } from "./og-image-loader";

/**
 * Renders a Next.js ImageResponse and converts it to a compact JPEG (~40-100 KB)
 * so messaging crawlers like WhatsApp reliably display link preview thumbnails
 * within their ~300 KB size limit.
 */
export async function renderOgImageResponse(
  element: ReactElement,
  size: { width: number; height: number } = { width: 1200, height: 630 }
): Promise<Response> {
  const imageResponse = new ImageResponse(element, size);
  const pngBuffer = Buffer.from(await imageResponse.arrayBuffer());

  const sharp = await loadSharp();
  if (sharp) {
    try {
      const jpegBuffer = await sharp(pngBuffer)
        .jpeg({ quality: 84, mozjpeg: true })
        .toBuffer();

      return new Response(new Uint8Array(jpegBuffer), {
        status: 200,
        headers: {
          "Content-Type": "image/jpeg",
          "Cache-Control": "public, max-age=300, s-maxage=300, stale-while-revalidate=86400",
        },
      });
    } catch {
      // Fall back to PNG ImageResponse buffer below
    }
  }

  return new Response(new Uint8Array(pngBuffer), {
    status: 200,
    headers: {
      "Content-Type": "image/png",
      "Cache-Control": "public, max-age=300, s-maxage=300, stale-while-revalidate=86400",
    },
  });
}
