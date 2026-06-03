"use client";

import { useState } from "react";
import Link from "next/link";
import { createTripAction } from "@/app/actions";
import DatePicker from "react-datepicker";
import "react-datepicker/dist/react-datepicker.css";
import { ko } from "date-fns/locale/ko";

const COUNTRY_CURRENCY_MAP = {
  KOR: { name: "대한민국", currency: "KRW", cities: ["서울", "제주", "부산"] },
  JPN: { name: "일본", currency: "JPY", cities: ["가고시마", "도쿄", "오사카", "후쿠오카", "삿포로", "오키나와"] },
  CHN: { name: "중국", currency: "CNY", cities: ["베이징", "상하이", "청두", "광저우", "칭다오"] },
  TWN: { name: "대만", currency: "TWD", cities: ["타이베이", "가오슝", "타이중"] },
  THA: { name: "태국", currency: "THB", cities: ["방콕", "치앙마이", "푸켓"] },
  USA: { name: "미국", currency: "USD", cities: ["하와이", "뉴욕", "로스앤젤레스", "샌프란시스코"] },
  FRA: { name: "프랑스", currency: "EUR", cities: ["파리"] }
};

export function NewTripClient() {
  const [selectedCountry, setSelectedCountry] = useState<keyof typeof COUNTRY_CURRENCY_MAP>("JPN");
  const [selectedCity, setSelectedCity] = useState("가고시마");
  const [title, setTitle] = useState("");

  const currentCountryInfo = COUNTRY_CURRENCY_MAP[selectedCountry];

  function handleCountryChange(countryKey: keyof typeof COUNTRY_CURRENCY_MAP) {
    setSelectedCountry(countryKey);
    const info = COUNTRY_CURRENCY_MAP[countryKey];
    if (info && info.cities[0]) {
      setSelectedCity(info.cities[0]);
    }
  }

  // Set default dates
  const today = new Date();
  const nextWeek = new Date();
  nextWeek.setDate(today.getDate() + 5);

  const formatDateString = (d: Date) => {
    const yyyy = d.getFullYear();
    const mm = String(d.getMonth() + 1).padStart(2, "0");
    const dd = String(d.getDate()).padStart(2, "0");
    return `${yyyy}-${mm}-${dd}`;
  };

  const [dateRange, setDateRange] = useState<[Date | null, Date | null]>([
    today,
    nextWeek
  ]);
  const [startD, endD] = dateRange;

  const startDate = startD ? formatDateString(startD) : "";
  const endDate = endD ? formatDateString(endD) : "";

  // Auto pack Country/City info inside description as JSON string for storage
  const packedDescription = JSON.stringify({
    country: currentCountryInfo.name,
    city: selectedCity
  });

  return (
    <section className="narrow-panel" style={{ padding: "40px 24px", display: "flex", flexDirection: "column", minHeight: "85vh", justifyContent: "center" }}>
      <div className="card" style={{ padding: "28px 24px", borderRadius: "28px", boxShadow: "var(--shadow-md)", border: "1px solid var(--border)", position: "relative" }}>
        
        {/* Close Button */}
        <Link 
          href="/trips" 
          style={{
            position: "absolute",
            top: "20px",
            right: "20px",
            fontSize: "20px",
            color: "var(--muted)",
            width: "36px",
            height: "36px",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            borderRadius: "50%",
            backgroundColor: "var(--bg)",
            border: "1px solid var(--border)"
          }}
        >
          <i className="fa-solid fa-xmark"></i>
        </Link>

        <p className="section-kicker" style={{ fontSize: "11px", fontWeight: 700, color: "var(--accent)", letterSpacing: "0.1em", marginBottom: "6px" }}>
          Create New Adventure
        </p>
        <h1 style={{ fontSize: "24px", fontWeight: 900, color: "var(--fg)", marginBottom: "20px" }}>새 여행 만들기</h1>

        <form className="stacked-form" action={createTripAction}>
          {/* Country/City packed inside description metadata */}
          <input type="hidden" name="description" value={packedDescription} />

          <div className="input-group">
            <label>여행 제목</label>
            <input 
              name="title" 
              type="text" 
              placeholder="예: 가고시마 힐링 투어, 도쿄 미식 여행"
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--bg)" }}
              required 
            />
          </div>

          <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: "12px", marginBottom: "16px" }}>
            <div>
              <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "6px" }}>여행 국가</label>
              <select 
                value={selectedCountry}
                onChange={(e) => handleCountryChange(e.target.value as any)}
                style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", height: "46px", backgroundColor: "var(--surface)" }}
              >
                {Object.entries(COUNTRY_CURRENCY_MAP).map(([key, info]) => (
                  <option key={key} value={key}>{info.name}</option>
                ))}
              </select>
            </div>
            <div>
              <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "6px" }}>대표 도시</label>
              <select 
                value={selectedCity}
                onChange={(e) => setSelectedCity(e.target.value)}
                style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", height: "46px", backgroundColor: "var(--surface)" }}
              >
                {currentCountryInfo.cities.map((city) => (
                  <option key={city} value={city}>{city}</option>
                ))}
              </select>
            </div>
          </div>

          <div className="input-group">
            <label>자동 지정 통화 (국가 선택에 연동)</label>
            <input 
              name="baseCurrency" 
              type="text" 
              value={currentCountryInfo.currency} 
              style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", backgroundColor: "oklch(95% 0 0)", fontWeight: "bold", color: "var(--muted)", textAlign: "center" }}
              readOnly 
              required 
            />
          </div>

          {/* Hidden inputs for form action submit */}
          <input type="hidden" name="startDate" value={startDate} />
          <input type="hidden" name="endDate" value={endDate} />

          <div className="input-group" style={{ marginBottom: "24px" }}>
            <label>여행 일정 선택</label>
            <div className="datepicker-input-wrapper">
              <DatePicker
                selectsRange={true}
                startDate={startD ?? null}
                endDate={endD ?? null}
                onChange={(update) => {
                  setDateRange(update);
                }}
                dateFormat="yyyy년 MM월 dd일"
                locale={ko}
                placeholderText="여행 시작일과 종료일을 선택하세요"
                className="datepicker-input"
                required
              />
              <i className="fa-regular fa-calendar"></i>
            </div>
          </div>

          <div style={{ display: "flex", gap: "10px" }}>
            <Link 
              href="/trips" 
              className="btn-secondary" 
              style={{ flex: 1, padding: "14px", borderRadius: "12px", display: "flex", alignItems: "center", justifyContent: "center", fontSize: "14px", fontWeight: 700 }}
            >
              닫기
            </Link>
            <button 
              className="btn-primary" 
              type="submit" 
              style={{ flex: 2, padding: "14px", borderRadius: "12px", fontSize: "14px", fontWeight: 800 }}
            >
              <i className="fa-solid fa-plane-departure"></i> 여행 생성 완료
            </button>
          </div>
        </form>
      </div>
    </section>
  );
}
