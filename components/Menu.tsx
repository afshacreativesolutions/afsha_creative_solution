"use client";

import dynamic from "next/dynamic";
import { useMenu } from "@/context/menuContext";
import type { CmsMegaMenuSetting } from "@/lib/cms/types";

const MenuContent = dynamic(() => import("./MenuContent"));

const Menu = ({ megaMenu }: { megaMenu?: CmsMegaMenuSetting }) => {
  const { menu } = useMenu();

  return (
    <div
      id="site-menu"
      aria-hidden={!menu}
      className={`fixed inset-0 z-40 h-screen [@supports(height:100dvh)]:h-dvh overflow-y-auto overscroll-contain bg-[rgba(18,18,18,0.98)] pt-16 transition-all duration-300 ease-in-out ${
        menu
          ? "pointer-events-auto visible translate-x-0 opacity-100"
          : "pointer-events-none invisible translate-x-full opacity-0"
      }`}
    >
      {menu && <MenuContent megaMenu={megaMenu} />}
    </div>
  );
};

export default Menu;
