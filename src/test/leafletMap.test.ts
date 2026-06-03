import { describe, expect, it } from "bun:test";
import { escapePopupText } from "@/components/LeafletMap";

describe("Leaflet map popup escaping", () => {
  it("escapes user-controlled place names before building popup HTML", () => {
    // Given
    const unsafeName = "<img src=x onerror=alert('trip')>&\"";

    // When
    const escaped = escapePopupText(unsafeName);

    // Then
    expect(escaped).toBe("&lt;img src=x onerror=alert(&#39;trip&#39;)&gt;&amp;&quot;");
  });
});
