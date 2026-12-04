import { readFile } from "node:fs/promises";
import path from "node:path";
import { resolveOgPhotoDataUri } from "@/lib/og-image-loader";
import { renderOgImageResponse } from "@/lib/og-response";

export const runtime = "nodejs";
export const revalidate = 300;
export const alt =
  "Afsha Creative Solution — bespoke metal gates and architectural railings in Moradabad";
export const size = { width: 1200, height: 630 };
export const contentType = "image/jpeg";

export default async function OpenGraphImage() {
  const photo = await resolveOgPhotoDataUri(["/images/afsha-home-og.jpg"]);
  const logoBytes = await readFile(
    path.join(process.cwd(), "assets", "Logo", "Logo Mark Transperent.png")
  );
  const logoMark = `data:image/png;base64,${logoBytes.toString("base64")}`;

  return renderOgImageResponse(
    <div
      style={{
        width: "100%",
        height: "100%",
        display: "flex",
        position: "relative",
        overflow: "hidden",
        backgroundColor: "#171513",
        color: "#F4EBDD",
        fontFamily: "Arial, Helvetica, sans-serif",
      }}
    >
      {photo ? (
        // eslint-disable-next-line @next/next/no-img-element
        <img
          src={photo}
          alt=""
          style={{
            position: "absolute",
            inset: 0,
            width: "100%",
            height: "100%",
            objectFit: "cover",
          }}
        />
      ) : null}
      <div
        style={{
          width: "520px",
          height: "100%",
          display: "flex",
          flexDirection: "column",
          justifyContent: "center",
          padding: "46px 38px 42px 58px",
          background: "linear-gradient(90deg, rgba(23,21,19,0.38), rgba(74,23,21,0.06))",
          position: "relative",
        }}
      >
        <div style={{ display: "flex", flexDirection: "column", alignItems: "flex-start", marginBottom: "20px" }}>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img
            src={logoMark}
            alt=""
            style={{ width: "34px", height: "41px", objectFit: "contain", marginBottom: "8px" }}
          />
          <span
            style={{
              fontSize: "24px",
              lineHeight: 1.1,
              fontWeight: 800,
              letterSpacing: "0.22em",
              color: "#C6A15B",
            }}
          >
            AFSHA
          </span>
          <span
            style={{
              marginTop: "5px",
              fontSize: "12px",
              letterSpacing: "0.19em",
              color: "#F4EBDD",
            }}
          >
            CREATIVE SOLUTION
          </span>
        </div>
        <div
          style={{
            width: "52px",
            height: "3px",
            backgroundColor: "#C6A15B",
            marginBottom: "19px",
          }}
        />
        <h1
          style={{
            margin: 0,
            fontSize: "35px",
            lineHeight: 1.16,
            fontWeight: 700,
            letterSpacing: "-0.025em",
            color: "#F4EBDD",
          }}
        >
          Bespoke Metal Gates,
          <br />
          Architectural Railings
          <br />
          &amp; Custom Metalwork
        </h1>
        <p
          style={{
            margin: "16px 0 18px",
            fontSize: "15px",
            lineHeight: 1.4,
            color: "#F4EBDD",
          }}
        >
          शान आपकी, कारीगरी हमारी।
        </p>
        <div style={{ display: "flex", flexDirection: "column", gap: "7px" }}>
          <span style={{ fontSize: "12px", color: "#E8D6B5" }}>
            Custom Gates  ·  Stair Railings
          </span>
          <span style={{ fontSize: "12px", color: "#E8D6B5" }}>
            Balcony Railings  ·  Architectural Metalwork
          </span>
        </div>
        <span
          style={{
            marginTop: "24px",
            fontSize: "12px",
            letterSpacing: "0.04em",
            color: "#C6A15B",
          }}
        >
          MORADABAD, UTTAR PRADESH, INDIA
        </span>
      </div>
    </div>,
    size
  );
}
