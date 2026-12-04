"use client";

import { useEffect, useRef, useState } from "react";
import { getImageProps } from "next/image";
import Link from "next/link";
import AnimatedButton from "./AnimatedButton";
import { useOptionalEnquiry } from "@/components/lead/EnquiryContext";
import type { CmsButtonConfig } from "@/lib/cms/types";
import { trackEvent } from "@/lib/tracker";

export type HeroProps = {
  eyebrow?: string;
  heading?: string;
  subtitle?: string;
  primaryButton?: CmsButtonConfig | null;
  secondaryButton?: CmsButtonConfig | null;
  scrollLabel?: string;
  videoDesktopWebm?: string;
  videoDesktopMp4?: string;
  videoMobileMp4?: string;
  videoPoster?: string;
};

const DEFAULT_MOBILE_HERO_VIDEO = "/videos/HeroMobileRatio/hero-mobile.mp4";
const DEFAULT_MOBILE_HERO_POSTER = "/videos/HeroMobileRatio/hero-mobile-poster.webp";
const LEGACY_MOBILE_HERO_VIDEOS = new Set([
  "/videos/hero-mobile.mp4",
  "/videos/HeroMobileRatio/Untitled_Scene_10-04_12_00_58_e1b928d2.mp4",
]);

const Hero = ({
  eyebrow = "THE ART OF CUSTOM METALWORK",
  heading = "AFSHA",
  subtitle = "BESPOKE METAL FABRICATION & ARCHITECTURAL RAILINGS\nCRAFTED FOR ELEGANCE. BUILT FOR LIFE.",
  primaryButton = { label: "Explore Collection", href: "#collection" },
  secondaryButton = { label: "Book Consultation", href: "/contact" },
  scrollLabel = "SCROLL TO EXPLORE",
  videoDesktopWebm = "/videos/hero-desktop.webm",
  videoDesktopMp4 = "/videos/hero-desktop.mp4",
  videoMobileMp4 = DEFAULT_MOBILE_HERO_VIDEO,
  videoPoster = "/videos/hero-poster.webp",
}: HeroProps) => {
  const isDefaultMobileVideo =
    !videoMobileMp4 || LEGACY_MOBILE_HERO_VIDEOS.has(videoMobileMp4);
  const resolvedMobileMp4 = isDefaultMobileVideo
    ? DEFAULT_MOBILE_HERO_VIDEO
    : videoMobileMp4;
  const resolvedMobilePoster = isDefaultMobileVideo
    ? DEFAULT_MOBILE_HERO_POSTER
    : videoPoster;

  const sectionRef = useRef<HTMLElement>(null);
  const videoRef = useRef<HTMLVideoElement>(null);
  const enquiry = useOptionalEnquiry();
  const [isVideoReady, setIsVideoReady] = useState(false);
  const [videoConfig, setVideoConfig] = useState<{
    shouldLoad: boolean;
    isMobile: boolean;
  }>({ shouldLoad: false, isMobile: false });

  useEffect(() => {
    const prefersReducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (prefersReducedMotion) return;

    const conn = (
      navigator as unknown as { connection?: { saveData?: boolean; effectiveType?: string } }
    ).connection;
    if (conn?.saveData || conn?.effectiveType === "slow-2g" || conn?.effectiveType === "2g") {
      return;
    }

    const mobileQuery = window.matchMedia("(max-width: 767px)");
    const updateVideoConfig = () => {
      setIsVideoReady(false);
      setVideoConfig({
        shouldLoad: true,
        isMobile: mobileQuery.matches,
      });
    };

    let started = false;
    let timeoutId: ReturnType<typeof setTimeout> | undefined;

    const startVideo = () => {
      if (started) return;
      started = true;
      updateVideoConfig();
    };

    const events: Array<keyof WindowEventMap> = [
      "pointerdown",
      "keydown",
      "scroll",
      "touchstart",
    ];
    for (const evt of events) {
      window.addEventListener(evt, startVideo, { once: true, passive: true });
    }

    // Defer video download until first interaction or post-load fallback so it does not compete with LCP
    const scheduleVideo = () => {
      timeoutId = setTimeout(startVideo, 5000);
    };

    if (document.readyState === "complete") {
      scheduleVideo();
    } else {
      window.addEventListener("load", scheduleVideo, { once: true });
    }

    const handleMediaChange = () => {
      if (started) updateVideoConfig();
    };
    mobileQuery.addEventListener("change", handleMediaChange);

    return () => {
      for (const evt of events) {
        window.removeEventListener(evt, startVideo);
      }
      window.removeEventListener("load", scheduleVideo);
      if (timeoutId !== undefined) {
        clearTimeout(timeoutId);
      }
      mobileQuery.removeEventListener("change", handleMediaChange);
    };
  }, []);

  useEffect(() => {
    const video = videoRef.current;
    if (!videoConfig.shouldLoad || !video) return;

    video.load();
    video.play().catch(() => {
      // Autoplay policy or low-power mode handling
    });

    const target = sectionRef.current;
    if (!target || typeof IntersectionObserver === "undefined") return;

    const observer = new IntersectionObserver(
      ([entry]) => {
        if (entry.isIntersecting) {
          if (video.paused) {
            video.play().catch(() => {});
          }
        } else if (!video.paused) {
          video.pause();
        }
      },
      { threshold: 0.05 }
    );

    observer.observe(target);
    return () => observer.disconnect();
  }, [videoConfig.shouldLoad, videoConfig.isMobile]);

  const subtitleLines = subtitle.split("\n").filter(Boolean);
  const posterAlt =
    "Custom metal gates and architectural railings fabricated by Afsha Creative Solutions";
  const {
    props: { srcSet: desktopPosterSrcSet, src: desktopPosterSrc },
  } = getImageProps({
    alt: posterAlt,
    src: videoPoster,
    width: 1280,
    height: 720,
    sizes: "100vw",
  });
  const { props: mobilePosterProps } = getImageProps({
    alt: posterAlt,
    src: resolvedMobilePoster,
    width: 540,
    height: 960,
    sizes: "100vw",
  });

  return (
    <section
      ref={sectionRef}
      className="relative -mt-16 h-screen [@supports(height:100svh)]:h-[100svh] min-h-[600px] w-full overflow-hidden"
    >
      <div className="absolute inset-0">
        <picture className="absolute inset-0 block h-full w-full">
          <source media="(min-width: 768px)" srcSet={desktopPosterSrcSet || desktopPosterSrc} sizes="100vw" />
          <img
            {...mobilePosterProps}
            alt={posterAlt}
            style={undefined}
            fetchPriority="high"
            loading="eager"
            decoding="async"
            className="h-full w-full object-cover"
          />
        </picture>
        <video
          key={videoConfig.isMobile ? "mobile" : "desktop"}
          ref={videoRef}
          onLoadedData={() => setIsVideoReady(true)}
          onPlaying={() => setIsVideoReady(true)}
          className={`absolute inset-0 z-0 h-full w-full object-cover transition-opacity duration-500 ${
            isVideoReady ? "opacity-100" : "opacity-0"
          }`}
          autoPlay
          muted
          playsInline
          preload={videoConfig.shouldLoad ? "auto" : "none"}
        >
          {videoConfig.shouldLoad &&
            (videoConfig.isMobile ? (
              <source src={resolvedMobileMp4} type="video/mp4" />
            ) : (
              <>
                <source src={videoDesktopMp4} type="video/mp4" />
                <source src={videoDesktopWebm} type="video/webm" />
              </>
            ))}
        </video>
        <div className="absolute inset-0 z-5 bg-gradient-to-b from-black/55 via-black/45 to-black/75" />

        <div className="absolute inset-0 z-10 flex flex-col items-center justify-center gap-3 px-4 pt-16 sm:gap-5">
          {eyebrow && (
            <div className="rounded-full border border-textGold/25 bg-black/60 px-3.5 py-1 text-center text-[9px] font-light tracking-[0.14em] text-textGold backdrop-blur-sm sm:text-[11px] sm:tracking-[0.2em]">
              {eyebrow}
            </div>
          )}
          <div className="max-w-full pl-[0.1em] text-center text-4xl font-light tracking-[0.2em] text-textWhite sm:text-7xl sm:tracking-[0.32em] lg:text-8xl lg:tracking-[0.4em]">
            {heading}
          </div>
          {subtitleLines.length > 0 && (
            <div className="max-w-3xl text-center text-xs leading-6 tracking-[0.08em] text-textWhite/90 sm:text-base sm:leading-7 sm:tracking-[0.18em] lg:text-lg">
              {subtitleLines.map((line, idx) => (
                <span key={idx}>
                  {line}
                  {idx < subtitleLines.length - 1 && <br />}
                </span>
              ))}
            </div>
          )}
          {(primaryButton || secondaryButton) && (
            <div className="mt-2 flex w-full max-w-[560px] flex-col items-center gap-2.5 sm:mt-5 sm:flex-row sm:justify-center sm:gap-4">
              {primaryButton &&
                (primaryButton.href === "#quote-modal" && enquiry ? (
                  <button
                    type="button"
                    onClick={() => {
                      void trackEvent("quote_cta_click", {
                        placement: "homepage_hero",
                        categorySlug: "gates",
                      });
                      enquiry.openEnquiryModal({
                        title: "Get a Free Metalwork Quote",
                        placement: "homepage_hero",
                        categorySlug: "gates",
                      });
                    }}
                    className="flex min-h-12 w-full justify-center sm:w-auto"
                  >
                    <AnimatedButton text={primaryButton.label} />
                  </button>
                ) : (
                  <Link
                    className="flex min-h-12 w-full justify-center sm:w-auto"
                    href={primaryButton.href}
                    target={primaryButton.href.startsWith("http") ? "_blank" : undefined}
                    rel={primaryButton.href.startsWith("http") ? "noopener noreferrer" : undefined}
                  >
                    <AnimatedButton text={primaryButton.label} />
                  </Link>
                ))}
              {secondaryButton && (
                <Link
                  className="flex min-h-12 w-full justify-center sm:w-auto"
                  href={secondaryButton.href}
                  target={secondaryButton.href.startsWith("http") ? "_blank" : undefined}
                  rel={secondaryButton.href.startsWith("http") ? "noopener noreferrer" : undefined}
                  onClick={() => {
                    if (secondaryButton.href.includes("wa.me")) {
                      void trackEvent("whatsapp_click", { placement: "homepage_hero" });
                    } else if (secondaryButton.href.startsWith("tel:")) {
                      void trackEvent("phone_click", { placement: "homepage_hero" });
                    } else {
                      void trackEvent("quote_cta_click", { placement: "homepage_hero_secondary" });
                    }
                  }}
                >
                  <AnimatedButton
                    iconColor="#CDA274"
                    textColor="#CDA274"
                    dotColor="#000000"
                    text={secondaryButton.label}
                  />
                </Link>
              )}
            </div>
          )}

          {scrollLabel && (
            <div className="mt-5 flex flex-col items-center justify-center gap-2 sm:mt-16 sm:gap-3">
              <div className="text-[9px] font-extralight tracking-[0.2em] text-textGray">
                {scrollLabel}
              </div>

              <div className="relative flex h-10 w-px justify-center bg-gradient-to-b from-textGray to-transparent">
                <div className="gold-stick h-6 w-px" />
              </div>
            </div>
          )}
        </div>
      </div>
    </section>
  );
};

export default Hero;
