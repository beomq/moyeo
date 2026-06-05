"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useState, useEffect } from "react";
import { useTripWorkspace } from "@/lib/useTripWorkspace";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

type TripNavProps = {
  readonly tripId: string;
};

export function TripNav({ tripId }: TripNavProps) {
  const pathname = usePathname();
  const { data: workspace } = useTripWorkspace(tripId);
  const [currentUserId, setCurrentUserId] = useState<string | null>(null);

  useEffect(() => {
    const supabase = createSupabaseBrowserClient();
    if (supabase) {
      supabase.auth.getUser().then(({ data }) => {
        if (data?.user) {
          setCurrentUserId(data.user.id);
        }
      });
    }
  }, []);

  const currentUserMember = workspace?.members.find((m) => m.id === currentUserId);
  const isViewer = currentUserMember?.role === "viewer";

  const navItems = [
    {
      href: `/trips/${tripId}`,
      label: "홈",
      icon: "fa-solid fa-house",
      exact: true
    },
    {
      href: `/trips/${tripId}/schedule`,
      label: "일정",
      icon: "fa-solid fa-calendar",
      exact: false
    },
    {
      href: `/trips/${tripId}/places`,
      label: "장소",
      icon: "fa-solid fa-map-pin",
      exact: false
    },
    {
      href: `/trips/${tripId}/expenses`,
      label: "경비",
      icon: "fa-solid fa-receipt",
      exact: false
    },
    {
      href: `/trips/${tripId}/photos`,
      label: "사진",
      icon: "fa-solid fa-camera",
      exact: false
    }
  ];

  const filteredNavItems = isViewer
    ? navItems.filter((item) => !item.href.endsWith("/expenses"))
    : navItems;

  return (
    <nav className="bottom-nav">
      {filteredNavItems.map((item) => {
        const isActive = item.exact
          ? pathname === item.href
          : pathname === item.href || pathname.startsWith(item.href + "/");

        return (
          <Link
            key={item.href}
            href={item.href}
            replace
            className={`nav-item ${isActive ? "active" : ""}`}
          >
            <i className={item.icon}></i>
            <span>{item.label}</span>
          </Link>
        );
      })}
    </nav>
  );
}
