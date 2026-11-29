"use client";

import React, { useEffect, useRef, useState } from "react";
import Image from "next/image";
import AnimatedButton from "./AnimatedButton";
import Link from "next/link";

export type VideosProps = {
  heading?: string;
  eyebrow?: string;
  description?: string;
  ctaLabel?: string;
  ctaHref?: string;
  videoPrimaryUrl?: string;
  videoPrimaryPoster?: string;
  videoSecondaryUrl?: string;
  videoSecondaryPoster?: string;
};

const Videos = ({
  heading = "THE ARTISANS OF METALWORK",
  eyebrow = "where skilled fabrication meets thoughtful design.",
  description = "At Afsha Creative Solution, metalwork is built around the details. From elegant stair and balcony railings to custom steel and iron gates, our workshop creates practical, made-to-measure solutions for homes, businesses, and construction projects. Every project is shaped by hands-on fabrication, careful finishing, and real-world experience.",
  ctaLabel = "OUR ARTISANS",
  ctaHref = "/contact",
  videoPrimaryUrl = "/videos/Process/process-video.mp4",
  videoPrimaryPoster = "/videos/Process/process-poster.webp",
  videoSecondaryUrl = "/videos/Products/products-video.mp4",
  videoSecondaryPoster = "/videos/Products/products-poster.webp",
}: VideosProps) => {
  const sectionRef = useRef<HTMLElement>(null);
  const video1 = useRef<HTMLVideoElement>(null);
  const video2 = useRef<HTMLVideoElement>(null);
  const [shouldLoad, setShouldLoad] = useState(false);
  const [v1Ready, setV1Ready] = useState(false);
  const [v2Ready, setV2Ready] = useState(false);

  useEffect(() => {
    const prefersReducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (prefersReducedMotion) return;

    const conn = (
      navigator as unknown as { connection?: { saveData?: boolean; effectiveType?: string } }
    ).connection;
    if (conn?.saveData || conn?.effectiveType === "slow-2g" || conn?.effectiveType === "2g") {
      return;
    }

    const currentSection = sectionRef.current;
    if (!currentSection) return;

    const observer = new IntersectionObserver(
      ([entry]) => {
        if (entry.isIntersecting) {
          setShouldLoad(true);
          const v1 = video1.current;
          const v2 = video2.current;
          if (v1) {
            v1.playbackRate = 0.5;
            if (v1.paused) v1.play().catch(() => {});
          }
          if (v2) {
            v2.playbackRate = 0.5;
            if (v2.paused) v2.play().catch(() => {});
          }
        } else {
          const v1 = video1.current;
          const v2 = video2.current;
          if (v1 && !v1.paused) v1.pause();
          if (v2 && !v2.paused) v2.pause();
        }
      },
      { rootMargin: "350px" }
    );

    observer.observe(currentSection);

    return () => {
      observer.disconnect();
    };
  }, []);

  useEffect(() => {
    if (!shouldLoad) return;
    for (const v of [video1.current, video2.current]) {
      if (!v) continue;
      v.playbackRate = 0.5;
      v.load();
      v.play().catch(() => {});
    }
  }, [shouldLoad]);

  return (
    <section
      ref={sectionRef}
      className="mx-auto flex min-h-0 w-full max-w-7xl flex-col items-center gap-8 px-4 py-16 sm:px-6 sm:py-20 lg:min-h-screen lg:flex-row"
    >
      <div className="flex min-h-0 w-full flex-col gap-7 p-0 sm:gap-9 sm:p-6 lg:min-h-[80vh] lg:w-1/2 lg:justify-between">
        <div className="font-heading text-2xl font-extralight tracking-[0.01em] sm:text-3xl">
          {heading}
          {eyebrow && (
            <div className="mt-4 text-[10px] font-light tracking-[0.14em] text-textGold sm:text-[11px] sm:tracking-[0.2em]">
              {eyebrow}
              <div className="mt-2 w-12 border-b border-textGold/60" />
            </div>
          )}
        </div>
        <div className="relative h-[220px] w-full max-w-[500px] overflow-hidden rounded-xl bg-[#111] sm:h-[280px] lg:h-[250px]">
          <Image
            src={videoPrimaryPoster}
            alt="Metal fabrication workshop process"
            fill
            sizes="(max-width: 640px) 100vw, 500px"
            className="object-cover"
          />
          <video
            ref={video1}
            poster={videoPrimaryPoster}
            onLoadedData={() => setV1Ready(true)}
            onPlaying={() => setV1Ready(true)}
            className={`absolute inset-0 z-0 h-full w-full object-cover transition-opacity duration-500 ${
              v1Ready ? "opacity-100" : "opacity-0"
            }`}
            muted
            playsInline
            preload={shouldLoad ? "auto" : "none"}
            loop
          >
            {shouldLoad && <source src={videoPrimaryUrl} type="video/mp4" />}
          </video>
        </div>
        <div className="text-sm leading-7 text-textGray sm:text-base">{description}</div>
        {ctaLabel && (
          <div className="md:flex hidden w-full justify-center sm:w-auto">
            <Link href={ctaHref || "/contact"}>
              <AnimatedButton text={ctaLabel} />
            </Link>
          </div>
        )}
      </div>

      <div className="w-full lg:w-1/2">
        <div className="relative h-[min(110vw,440px)] min-h-[260px] w-full overflow-hidden rounded-xl bg-[#111] sm:h-[32rem] lg:h-[42rem]">
          <Image
            src={videoSecondaryPoster}
            alt="Custom fabricated architectural metalwork products"
            fill
            sizes="(max-width: 1024px) 100vw, 50vw"
            className="object-cover"
          />
          <video
            ref={video2}
            poster={videoSecondaryPoster}
            onLoadedData={() => setV2Ready(true)}
            onPlaying={() => setV2Ready(true)}
            className={`absolute inset-0 z-0 h-full w-full object-cover transition-opacity duration-500 ${
              v2Ready ? "opacity-100" : "opacity-0"
            }`}
            muted
            playsInline
            preload={shouldLoad ? "auto" : "none"}
            loop
          >
            {shouldLoad && <source src={videoSecondaryUrl} type="video/mp4" />}
          </video>
        </div>
      </div>
    </section>
  );
};

export default Videos;
