"use client";

import { useEffect, useState } from "react";
import Script from "next/script";
import { useOptionalConsent } from "@/components/consent/ConsentProvider";

const gaId = process.env.NEXT_PUBLIC_GA_MEASUREMENT_ID || "G-E6KH865KY2";
const gtmId = process.env.NEXT_PUBLIC_GTM_ID || "GTM-MXCFXXJR";
const metaPixelId = process.env.NEXT_PUBLIC_META_PIXEL_ID || "1790160535434214";
const googleAdsId = process.env.NEXT_PUBLIC_GOOGLE_ADS_ID;
const clarityId = process.env.NEXT_PUBLIC_CLARITY_PROJECT_ID || "znukpa576p";

export default function Analytics() {
  const consentState = useOptionalConsent();
  const hasAnalyticsConsent = consentState?.consent?.categories.analytics === true;
  const hasAdvertisingConsent = consentState?.consent?.categories.advertising === true;
  const [tagsReady, setTagsReady] = useState(false);

  useEffect(() => {
    if (tagsReady) return;

    let fallbackTimer: ReturnType<typeof setTimeout> | undefined;

    const activate = () => {
      setTagsReady(true);
    };

    const scheduleFallback = () => {
      fallbackTimer = setTimeout(activate, 5500);
    };

    const events: Array<keyof WindowEventMap> = [
      "pointerdown",
      "keydown",
      "scroll",
      "touchstart",
    ];
    for (const evt of events) {
      window.addEventListener(evt, activate, { once: true, passive: true });
    }

    if (document.readyState === "complete") {
      scheduleFallback();
    } else {
      window.addEventListener("load", scheduleFallback, { once: true });
    }

    return () => {
      for (const evt of events) {
        window.removeEventListener(evt, activate);
      }
      window.removeEventListener("load", scheduleFallback);
      if (fallbackTimer !== undefined) {
        clearTimeout(fallbackTimer);
      }
    };
  }, [tagsReady]);

  return (
    <>
      {/* 1. Google Consent Mode v2 Default State (Executes synchronously before tags load) */}
      <script
        id="google-consent-mode-default"
        dangerouslySetInnerHTML={{
          __html: `
            window.dataLayer = window.dataLayer || [];
            function gtag(){dataLayer.push(arguments);}
            gtag('consent', 'default', {
              'ad_storage': 'denied',
              'ad_user_data': 'denied',
              'ad_personalization': 'denied',
              'analytics_storage': 'denied',
              'personalization_storage': 'denied',
              'wait_for_update': 500
            });
          `,
        }}
      />

      {/* 2. Google Tag Manager (GTM) */}
      {tagsReady && gtmId && (
        <>
          <Script id="gtm" strategy="afterInteractive">
            {`(function(w,d,s,l,i){w[l]=w[l]||[];w[l].push({'gtm.start':new Date().getTime(),event:'gtm.js'});var f=d.getElementsByTagName(s)[0],j=d.createElement(s),dl=l!='dataLayer'?'&l='+l:'';j.async=true;j.src='https://www.googletagmanager.com/gtm.js?id='+i+dl;f.parentNode.insertBefore(j,f);})(window,document,'script','dataLayer','${gtmId}');`}
          </Script>
          <noscript>
            <iframe
              src={`https://www.googletagmanager.com/ns.html?id=${gtmId}`}
              height="0"
              width="0"
              style={{ display: "none", visibility: "hidden" }}
            />
          </noscript>
        </>
      )}

      {/* 3. Google Analytics 4 (GA4) */}
      {tagsReady && gaId && (
        <>
          <Script
            src={`https://www.googletagmanager.com/gtag/js?id=${gaId}`}
            strategy="afterInteractive"
          />
          <Script id="ga4" strategy="afterInteractive">
            {`
              gtag('js', new Date());
              gtag('config', '${gaId}', {
                send_page_view: false, // Page views managed cleanly via App Router
                anonymize_ip: true
              });
            `}
          </Script>
        </>
      )}

      {/* 4. Google Ads Conversion Tag (if configured) */}
      {tagsReady && googleAdsId && (
        <Script id="google-ads" strategy="afterInteractive">
          {`
            gtag('config', '${googleAdsId}');
          `}
        </Script>
      )}

      {/* 5. Meta Pixel (loaded only after explicit advertising consent) */}
      {tagsReady && metaPixelId && hasAdvertisingConsent && (
        <Script id="meta-pixel" strategy="afterInteractive">
          {`
            !function(f,b,e,v,n,t,s)
            {if(f.fbq)return;n=f.fbq=function(){n.callMethod?
            n.callMethod.apply(n,arguments):n.queue.push(arguments)};
            if(!f._fbq)f._fbq=n;n.push=n;n.loaded=!0;n.version='2.0';
            n.queue=[];t=b.createElement(e);t.async=!0;
            t.src=v;s=b.getElementsByTagName(e)[0];
            s.parentNode.insertBefore(t,s)}(window, document,'script',
            'https://connect.facebook.net/en_US/fbevents.js');
            fbq('init', '${metaPixelId}');
            fbq('consent', 'grant');
            fbq('track', 'PageView');
          `}
        </Script>
      )}

      {/* 6. Microsoft Clarity (with Consent Mode v2) */}
      {tagsReady && clarityId && (
        <Script id="microsoft-clarity" strategy="afterInteractive">
          {`
            (function(c,l,a,r,i,t,y){
              c[a]=c[a]||function(){(c[a].q=c[a].q||[]).push(arguments)};
              t=l.createElement(r);t.async=1;t.src="https://www.clarity.ms/tag/"+i+"?ref=bwt";
              y=l.getElementsByTagName(r)[0];y.parentNode.insertBefore(t,y);
            })(window, document, "clarity", "script", "${clarityId}");
            window.clarity("consentv2", {
              ad_Storage: "${hasAdvertisingConsent ? "granted" : "denied"}",
              analytics_Storage: "${hasAnalyticsConsent ? "granted" : "denied"}"
            });
          `}
        </Script>
      )}
    </>
  );
}
