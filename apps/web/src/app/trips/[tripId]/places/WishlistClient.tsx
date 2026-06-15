"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  removeWishlistPlaceAction,
  addShoppingItemAction,
  updateShoppingItemAction,
  toggleShoppingPurchasedAction,
  deleteShoppingItemAction
} from "@/app/actions";
import { TripNav } from "@/components/TripNav";
import { placeCategoryLabels } from "@/lib/constants";
import { parseScheduleMeta } from "@/lib/scheduleWishlist";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import type { Place, ScheduleItem, ScheduleVote, ShoppingItem, Trip, TripMember } from "@/lib/types";
import { AddPlaceModal } from "./AddPlaceModal";

type WishlistClientProps = {
  readonly trip: Trip;
  readonly wishlistSchedules: readonly ScheduleItem[];
  readonly places: readonly Place[];
  readonly members: readonly TripMember[];
  readonly scheduleVotes: readonly ScheduleVote[];
  readonly shoppingItems: readonly ShoppingItem[];
};

export function WishlistClient({ trip, wishlistSchedules, places, members, scheduleVotes, shoppingItems }: WishlistClientProps) {
  const router = useRouter();
  const [isAddOpen, setIsAddOpen] = useState(false);
  const [currentUserId, setCurrentUserId] = useState<string | null>(null);

  // 세그먼트 뷰 모드
  const [viewMode, setViewMode] = useState<"places" | "shopping">("places");

  // 쇼핑 물건 추가/편집 모달 상태
  const [shopModalOpen, setShopModalOpen] = useState(false);
  const [editingItem, setEditingItem] = useState<ShoppingItem | null>(null);
  const [shopName, setShopName] = useState("");
  const [shopCategory, setShopCategory] = useState("alcohol");
  const [shopTargetPrice, setShopTargetPrice] = useState("");
  const [shopMemo, setShopMemo] = useState("");
  const [shopSaving, setShopSaving] = useState(false);

  // 구매 완료 입력 모달
  const [purchaseModal, setPurchaseModal] = useState<ShoppingItem | null>(null);
  const [purchasePrice, setPurchasePrice] = useState("");

  const SHOP_CATEGORIES = [
    { value: "alcohol", label: "🥃 주류" },
    { value: "cosmetics", label: "💄 화장품" },
    { value: "food", label: "🍫 식품" },
    { value: "electronics", label: "🔌 전자제품" },
    { value: "fashion", label: "👕 패션" },
    { value: "etc", label: "📦 기타" }
  ];

  function shopCategoryLabel(value: string): string {
    return SHOP_CATEGORIES.find((c) => c.value === value)?.label ?? "📦 기타";
  }

  // 카테고리별 그룹핑
  const groupedShopping = SHOP_CATEGORIES
    .map((cat) => ({ cat, items: shoppingItems.filter((it) => it.category === cat.value) }))
    .filter((g) => g.items.length > 0);

  useEffect(() => {
    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      return;
    }
    supabase.auth.getUser().then(({ data }) => {
      setCurrentUserId(data.user?.id ?? null);
    });
  }, []);

  const currentUserMember = members.find((m) => m.id === currentUserId);
  const isViewer = currentUserId !== null && currentUserMember?.role === "viewer";
  const isLoadingUser = currentUserId === null;

  async function handleDelete(scheduleId: string): Promise<void> {
    if (!confirm("이 장소를 삭제하시겠습니까?")) {
      return;
    }
    const formData = new FormData();
    formData.append("scheduleId", scheduleId);
    formData.append("tripId", trip.id);
    await removeWishlistPlaceAction(formData);
    router.refresh();
  }

  function openAddShop(): void {
    setEditingItem(null);
    setShopName("");
    setShopCategory("alcohol");
    setShopTargetPrice("");
    setShopMemo("");
    setShopModalOpen(true);
  }

  function openEditShop(item: ShoppingItem): void {
    setEditingItem(item);
    setShopName(item.name);
    setShopCategory(item.category);
    setShopTargetPrice(item.targetPrice != null ? String(item.targetPrice) : "");
    setShopMemo(item.memo);
    setShopModalOpen(true);
  }

  async function handleSaveShop(e: React.FormEvent): Promise<void> {
    e.preventDefault();
    if (!shopName.trim()) return;
    setShopSaving(true);
    const fd = new FormData();
    fd.append("tripId", trip.id);
    fd.append("name", shopName.trim());
    fd.append("category", shopCategory);
    fd.append("targetPrice", shopTargetPrice);
    fd.append("memo", shopMemo.trim());
    if (editingItem) {
      fd.append("id", editingItem.id);
      await updateShoppingItemAction(fd);
    } else {
      await addShoppingItemAction(fd);
    }
    setShopModalOpen(false);
    setShopSaving(false);
    router.refresh();
  }

  async function handleDeleteShop(id: string): Promise<void> {
    if (!confirm("이 물건을 삭제하시겠습니까?")) return;
    const fd = new FormData();
    fd.append("id", id);
    fd.append("tripId", trip.id);
    await deleteShoppingItemAction(fd);
    router.refresh();
  }

  async function handleTogglePurchase(item: ShoppingItem, price: string | null): Promise<void> {
    const fd = new FormData();
    fd.append("id", item.id);
    fd.append("tripId", trip.id);
    fd.append("isPurchased", String(!item.isPurchased));
    if (price != null) fd.append("actualPrice", price);
    await toggleShoppingPurchasedAction(fd);
    setPurchaseModal(null);
    setPurchasePrice("");
    router.refresh();
  }

  return (
    <div style={{ paddingBottom: "120px" }}>
      <header className="page-header glass" style={{ display: "flex", justifyContent: "space-between", alignItems: "center", padding: "16px 20px" }}>
        <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>{viewMode === "places" ? "가고싶은 장소" : "사고싶은 물건"}</h2>
      </header>

      {/* 세그먼트 토글 */}
      <div style={{ display: "flex", gap: "6px", padding: "12px 16px 4px" }}>
        <button
          onClick={() => setViewMode("places")}
          style={{
            flex: 1, padding: "8px", borderRadius: "10px", fontSize: "13px", fontWeight: 800,
            border: "none", cursor: "pointer",
            background: viewMode === "places" ? "var(--accent)" : "var(--bg)",
            color: viewMode === "places" ? "white" : "var(--muted)"
          }}
        >
          🗺️ 가고싶은 장소
        </button>
        <button
          onClick={() => setViewMode("shopping")}
          style={{
            flex: 1, padding: "8px", borderRadius: "10px", fontSize: "13px", fontWeight: 800,
            border: "none", cursor: "pointer",
            background: viewMode === "shopping" ? "var(--accent)" : "var(--bg)",
            color: viewMode === "shopping" ? "white" : "var(--muted)"
          }}
        >
          🛍️ 사고싶은 물건
        </button>
      </div>

      {/* 가고싶은 장소 뷰 */}
      {viewMode === "places" && (
        <>
          {wishlistSchedules.length === 0 ? (
            <div style={{ padding: "60px 24px", textAlign: "center" }}>
              <div style={{ width: "64px", height: "64px", borderRadius: "50%", background: "var(--accent-subtle)", color: "var(--accent)", display: "flex", alignItems: "center", justifyContent: "center", margin: "0 auto 16px", fontSize: "24px" }}>
                <i className="fa-regular fa-map"></i>
              </div>
              <h3 style={{ fontSize: "16px", fontWeight: 800, color: "var(--fg)", marginBottom: "8px" }}>가고싶은 장소가 없습니다</h3>
              <p style={{ fontSize: "13px", color: "var(--muted)", lineHeight: "1.6" }}>
                + 버튼으로 장소를 추가하고<br />팀원들과 투표해보세요!
              </p>
            </div>
          ) : (
            <div className="timeline" style={{ paddingTop: "16px" }}>
              {wishlistSchedules.map((schedule, index) => {
                const linkedPlace = schedule.placeId ? places.find((place) => place.id === schedule.placeId) : null;
                const categoryLabel = linkedPlace == null ? null : placeCategoryLabels[linkedPlace.category] ?? linkedPlace.category;
                const meta = parseScheduleMeta(schedule.description);
                const creator = members.find((m) => m.id === schedule.createdBy);

                return (
                  <div key={schedule.id} className="timeline-item">
                    <div className="time-node" style={{ fontSize: "11px", fontWeight: 800, color: "var(--accent)" }}>{index + 1}</div>
                    <Link
                      href={`/trips/${trip.id}/schedule/${schedule.id}`}
                      className="event-card"
                      style={{
                        display: "block",
                        textDecoration: "none",
                        color: "inherit",
                        borderLeft: "none",
                        position: "relative",
                        cursor: "pointer",
                        paddingRight: "44px"
                      }}
                    >
                      {/* Delete Button (Absolute Position) */}
                      {!isViewer && !isLoadingUser && (
                        <button
                          type="button"
                          onClick={(e) => {
                            e.preventDefault();
                            e.stopPropagation();
                            handleDelete(schedule.id);
                          }}
                          aria-label="가고싶은 장소 삭제"
                          style={{
                            position: "absolute",
                            top: "14px",
                            right: "12px",
                            width: "28px",
                            height: "28px",
                            borderRadius: "6px",
                            color: "var(--danger)",
                            background: "var(--bg)",
                            border: "1px solid var(--border)",
                            cursor: "pointer",
                            display: "flex",
                            alignItems: "center",
                            justifyContent: "center",
                            zIndex: 10
                          }}
                        >
                          <i className="fa-regular fa-trash-can" style={{ fontSize: "12px" }}></i>
                        </button>
                      )}

                      <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "6px" }}>
                        <span style={{ fontSize: "11px", fontWeight: 700, color: "var(--accent)", fontFamily: "var(--font-mono)" }}>
                          <i className="fa-regular fa-clock" style={{ marginRight: "4px" }}></i>미확정
                        </span>
                        <div style={{ display: "flex", gap: "6px", alignItems: "center" }}>
                          {creator && (
                            <span style={{ fontSize: "10px", fontWeight: 700, color: "var(--accent)", background: "var(--accent-subtle)", padding: "2px 7px", borderRadius: "6px" }}>
                              <i className="fa-regular fa-user" style={{ marginRight: "3px" }}></i>{creator.name}
                            </span>
                          )}
                          {categoryLabel === null ? null : (
                            <span style={{ fontSize: "10px", fontWeight: 700, color: "var(--muted)", background: "var(--bg)", padding: "2px 7px", borderRadius: "6px", border: "1px solid var(--border)" }}>
                              {categoryLabel}
                            </span>
                          )}
                        </div>
                      </div>

                      <div style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)", lineHeight: "1.3", marginBottom: "4px", paddingRight: "8px" }}>
                        {schedule.title}
                      </div>

                      {meta.memo && (
                        <div style={{ fontSize: "11px", color: "var(--muted)", overflow: "hidden", textOverflow: "ellipsis", display: "-webkit-box", WebkitLineClamp: 2, WebkitBoxOrient: "vertical", lineHeight: "1.5", maxHeight: "33px" }}>
                          {meta.memo}
                        </div>
                      )}
                    </Link>
                  </div>
                );
              })}
            </div>
          )}
        </>
      )}

      {/* 사고싶은 물건 뷰 */}
      {viewMode === "shopping" && (
        <div style={{ padding: "8px 0 0" }}>
          {shoppingItems.length === 0 ? (
            <div style={{ padding: "60px 24px", textAlign: "center" }}>
              <div style={{ width: "64px", height: "64px", borderRadius: "50%", background: "var(--accent-subtle)", color: "var(--accent)", display: "flex", alignItems: "center", justifyContent: "center", margin: "0 auto 16px", fontSize: "24px" }}>
                <i className="fa-solid fa-bag-shopping"></i>
              </div>
              <h3 style={{ fontSize: "16px", fontWeight: 800, color: "var(--fg)", marginBottom: "8px" }}>사고싶은 물건이 없습니다</h3>
              <p style={{ fontSize: "13px", color: "var(--muted)", lineHeight: "1.6" }}>
                + 버튼으로 물건과 기준가를 등록하고<br />가게에서 실제 가격과 비교해보세요!
              </p>
            </div>
          ) : (
            <div style={{ padding: "8px 16px" }}>
              {groupedShopping.map(({ cat, items }) => (
                <div key={cat.value} style={{ marginBottom: "16px" }}>
                  <div style={{ fontSize: "12px", fontWeight: 800, color: "var(--muted)", marginBottom: "8px", paddingLeft: "2px" }}>{cat.label}</div>
                  {items.map((item) => {
                    let diffLabel: { text: string; color: string } | null = null;
                    if (item.isPurchased && item.actualPrice != null && item.targetPrice != null && item.targetPrice > 0) {
                      const diff = Math.round(((item.actualPrice - item.targetPrice) / item.targetPrice) * 100);
                      if (diff < 0) diffLabel = { text: `${diff}% 저렴`, color: "var(--secondary)" };
                      else if (diff > 0) diffLabel = { text: `+${diff}% 비쌈`, color: "var(--danger)" };
                      else diffLabel = { text: "동일", color: "var(--muted)" };
                    }
                    const currencySymbol = item.currency === "JPY" ? "¥" : item.currency === "USD" ? "$" : "₩";
                    return (
                      <div key={item.id} className="card" style={{ marginBottom: "8px", padding: "14px 16px", borderRadius: "16px", opacity: item.isPurchased ? 0.7 : 1 }}>
                        <div style={{ display: "flex", justifyContent: "space-between", alignItems: "flex-start", marginBottom: "6px" }}>
                          <span style={{ fontSize: "15px", fontWeight: 800, color: "var(--fg)", textDecoration: item.isPurchased ? "line-through" : "none" }}>{item.name}</span>
                          <div style={{ display: "flex", gap: "8px", flexShrink: 0 }}>
                            <button onClick={() => openEditShop(item)} style={{ color: "var(--muted)", fontSize: "12px", background: "none", border: "none", cursor: "pointer" }}>
                              <i className="fa-regular fa-pen-to-square"></i>
                            </button>
                            <button onClick={() => handleDeleteShop(item.id)} style={{ color: "var(--danger)", opacity: 0.7, fontSize: "12px", background: "none", border: "none", cursor: "pointer" }}>
                              <i className="fa-regular fa-trash-can"></i>
                            </button>
                          </div>
                        </div>
                        <div style={{ display: "flex", alignItems: "center", gap: "12px", marginBottom: item.memo ? "6px" : "10px", fontSize: "13px" }}>
                          {item.targetPrice != null && (
                            <span style={{ color: "var(--muted)" }}>기준가 <strong style={{ color: "var(--fg)" }}>{currencySymbol}{item.targetPrice.toLocaleString()}</strong></span>
                          )}
                          {item.isPurchased && item.actualPrice != null && (
                            <span style={{ color: "var(--fg)" }}>실제 <strong>{currencySymbol}{item.actualPrice.toLocaleString()}</strong></span>
                          )}
                          {diffLabel && (
                            <span style={{ fontSize: "11px", fontWeight: 800, color: diffLabel.color, background: "var(--bg)", padding: "2px 8px", borderRadius: "6px" }}>{diffLabel.text}</span>
                          )}
                        </div>
                        {item.memo && <p style={{ fontSize: "12px", color: "var(--muted)", marginBottom: "10px", lineHeight: "1.4" }}>{item.memo}</p>}
                        <button
                          onClick={() => {
                            if (item.isPurchased) {
                              handleTogglePurchase(item, null);
                            } else {
                              setPurchaseModal(item);
                              setPurchasePrice("");
                            }
                          }}
                          style={{
                            width: "100%", padding: "8px", borderRadius: "10px", fontSize: "12px", fontWeight: 800,
                            border: "none", cursor: "pointer",
                            background: item.isPurchased ? "var(--bg)" : "var(--secondary-subtle)",
                            color: item.isPurchased ? "var(--muted)" : "var(--secondary)"
                          }}
                        >
                          {item.isPurchased ? "↩️ 구매 취소" : "✓ 구매 완료"}
                        </button>
                      </div>
                    );
                  })}
                </div>
              ))}
            </div>
          )}
        </div>
      )}

      {isAddOpen ? (
        <AddPlaceModal
          trip={trip}
          isWishlist
          redirectTo={`/trips/${trip.id}/places`}
          onClose={() => { setIsAddOpen(false); router.refresh(); }}
        />
      ) : null}

      {/* 물건 추가/편집 모달 */}
      {shopModalOpen && (
        <div
          style={{ position: "fixed", inset: 0, background: "rgba(0,0,0,0.5)", zIndex: 100, display: "flex", alignItems: "flex-end" }}
          onClick={() => setShopModalOpen(false)}
        >
          <div
            style={{ width: "100%", background: "var(--surface)", borderRadius: "24px 24px 0 0", padding: "24px 20px 0", maxHeight: "85vh", overflowY: "auto" }}
            onClick={(e) => e.stopPropagation()}
          >
            <h3 style={{ fontSize: "16px", fontWeight: 800, marginBottom: "16px" }}>{editingItem ? "물건 수정" : "사고싶은 물건 추가"}</h3>
            <form onSubmit={handleSaveShop}>
              <div style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>물건 이름 *</label>
                <input
                  value={shopName}
                  onChange={(e) => setShopName(e.target.value)}
                  placeholder="예: 야마자키 12년"
                  required
                  style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "14px", background: "var(--bg)", color: "var(--fg)", boxSizing: "border-box" }}
                />
              </div>
              <div style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>카테고리</label>
                <select
                  value={shopCategory}
                  onChange={(e) => setShopCategory(e.target.value)}
                  style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "14px", background: "var(--bg)", color: "var(--fg)" }}
                >
                  {SHOP_CATEGORIES.map((c) => <option key={c.value} value={c.value}>{c.label}</option>)}
                </select>
              </div>
              <div style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>기준가 (¥, 조사한 예상 가격)</label>
                <input
                  value={shopTargetPrice}
                  onChange={(e) => setShopTargetPrice(e.target.value.replace(/[^0-9]/g, ""))}
                  inputMode="numeric"
                  placeholder="12000"
                  style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "14px", background: "var(--bg)", color: "var(--fg)", boxSizing: "border-box" }}
                />
              </div>
              <div style={{ marginBottom: "16px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>메모 / 링크</label>
                <textarea
                  value={shopMemo}
                  onChange={(e) => setShopMemo(e.target.value)}
                  rows={2}
                  placeholder="면세 한도 확인 / 블로그 링크 등"
                  style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "13px", background: "var(--bg)", color: "var(--fg)", resize: "none", boxSizing: "border-box" }}
                />
              </div>
              <div style={{ display: "flex", gap: "8px", paddingBottom: "env(safe-area-inset-bottom, 24px)", marginBottom: "16px" }}>
                <button type="button" onClick={() => setShopModalOpen(false)} className="btn-secondary" style={{ flex: 1, padding: "12px" }}>취소</button>
                <button type="submit" disabled={shopSaving || !shopName.trim()} className="btn-primary" style={{ flex: 2, padding: "12px" }}>{shopSaving ? "저장 중..." : "저장"}</button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* 구매 완료 가격 입력 모달 */}
      {purchaseModal && (
        <div
          style={{ position: "fixed", inset: 0, background: "rgba(0,0,0,0.5)", zIndex: 100, display: "flex", alignItems: "flex-end" }}
          onClick={() => setPurchaseModal(null)}
        >
          <div
            style={{ width: "100%", background: "var(--surface)", borderRadius: "24px 24px 0 0", padding: "24px 20px 0" }}
            onClick={(e) => e.stopPropagation()}
          >
            <h3 style={{ fontSize: "16px", fontWeight: 800, marginBottom: "4px" }}>구매 완료</h3>
            <p style={{ fontSize: "13px", color: "var(--muted)", marginBottom: "16px" }}>{purchaseModal.name} — 실제 산 가격을 입력하면 기준가와 비교됩니다</p>
            <div style={{ marginBottom: "16px" }}>
              <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>실제 구매가 (¥)</label>
              <input
                value={purchasePrice}
                onChange={(e) => setPurchasePrice(e.target.value.replace(/[^0-9]/g, ""))}
                inputMode="numeric"
                autoFocus
                placeholder={purchaseModal.targetPrice != null ? String(purchaseModal.targetPrice) : "9800"}
                style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "14px", background: "var(--bg)", color: "var(--fg)", boxSizing: "border-box" }}
              />
            </div>
            <div style={{ display: "flex", gap: "8px", paddingBottom: "env(safe-area-inset-bottom, 24px)", marginBottom: "16px" }}>
              <button type="button" onClick={() => handleTogglePurchase(purchaseModal, "")} className="btn-secondary" style={{ flex: 1, padding: "12px" }}>가격 없이 완료</button>
              <button type="button" onClick={() => handleTogglePurchase(purchaseModal, purchasePrice)} className="btn-primary" style={{ flex: 2, padding: "12px" }}>구매 완료</button>
            </div>
          </div>
        </div>
      )}

      {/* Floating Add Button */}
      {!isViewer && !isLoadingUser && (
        <button
          onClick={() => viewMode === "places" ? setIsAddOpen(true) : openAddShop()}
          className="btn-fab"
          style={{ bottom: "100px", right: "24px" }}
          aria-label={viewMode === "places" ? "장소 추가" : "물건 추가"}
        >
          <i className="fa-solid fa-plus"></i>
        </button>
      )}

      <TripNav tripId={trip.id} />
    </div>
  );
}
