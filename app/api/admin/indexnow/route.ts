import { NextRequest, NextResponse } from "next/server";
import { requireAdminAction } from "@/lib/admin-auth";
import { getIndexNowConfig, notifyIndexNow } from "@/lib/indexnow";
import sitemap from "@/app/sitemap";

export async function GET() {
  try {
    await requireAdminAction();
    const config = getIndexNowConfig();
    return NextResponse.json({
      configured: Boolean(config.key),
      host: config.host,
      keyLocation: config.keyLocation,
    });
  } catch {
    return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  }
}

export async function POST(request: NextRequest) {
  try {
    await requireAdminAction();
  } catch {
    return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  }

  let body: { urls?: unknown; submitAll?: unknown } = {};
  try {
    body = (await request.json()) as { urls?: unknown; submitAll?: unknown };
  } catch {
    return NextResponse.json({ error: "Invalid JSON body." }, { status: 400 });
  }

  let targetUrls: string[] = [];
  if (body.submitAll === true) {
    const entries = await sitemap();
    targetUrls = entries.map((entry) => entry.url);
  } else if (Array.isArray(body.urls)) {
    targetUrls = body.urls.filter((item): item is string => typeof item === "string");
  }

  if (targetUrls.length === 0) {
    return NextResponse.json(
      { error: "Provide `urls: string[]` or `submitAll: true`." },
      { status: 400 }
    );
  }

  const result = await notifyIndexNow(targetUrls, { force: true, timeoutMs: 8000 });
  return NextResponse.json(result, { status: result.ok ? 200 : 502 });
}
