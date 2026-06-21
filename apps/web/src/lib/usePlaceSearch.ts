"use client";

import ky, { HTTPError } from "ky";
import { useState } from "react";
import { z } from "zod";
import { placeSearchResultsSchema, type PlaceSearchResult } from "./placeSearch";

const placeSearchErrorSchema = z.object({
  error: z.string().min(1)
});

type UsePlaceSearchResult = {
  readonly query: string;
  readonly setQuery: (query: string) => void;
  readonly results: readonly PlaceSearchResult[];
  readonly hasSearched: boolean;
  readonly isSearching: boolean;
  readonly errorMessage: string | null;
  readonly search: (prefix?: string) => Promise<void>;
  readonly reset: () => void;
};

export function usePlaceSearch(): UsePlaceSearchResult {
  const [query, setQuery] = useState("");
  const [results, setResults] = useState<readonly PlaceSearchResult[]>([]);
  const [hasSearched, setHasSearched] = useState(false);
  const [isSearching, setIsSearching] = useState(false);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  async function search(prefix?: string): Promise<void> {
    const trimmedQuery = query.trim();
    if (trimmedQuery.length === 0) {
      return;
    }

    setIsSearching(true);
    setHasSearched(true);
    setErrorMessage(null);

    const trimmedPrefix = prefix?.trim();
    const searchQuery = trimmedPrefix && !trimmedQuery.startsWith(trimmedPrefix)
      ? `${trimmedPrefix} ${trimmedQuery}`
      : trimmedQuery;

    try {
      const response = await ky
        .get("/api/places/search", {
          searchParams: { query: searchQuery },
          timeout: 10_000,
          retry: { limit: 0 }
        })
        .json<unknown>();
      const parsed = placeSearchResultsSchema.parse(response);
      setResults(parsed.results);
    } catch (error) {
      setResults([]);
      if (error instanceof HTTPError) {
        setErrorMessage(await placeSearchErrorMessage(error));
        return;
      }
      if (error instanceof Error) {
        setErrorMessage(error.message);
        return;
      }
      setErrorMessage("장소 검색 중 알 수 없는 오류가 발생했습니다.");
    } finally {
      setIsSearching(false);
    }
  }

  function reset(): void {
    setQuery("");
    setResults([]);
    setHasSearched(false);
    setIsSearching(false);
    setErrorMessage(null);
  }

  return {
    query,
    setQuery,
    results,
    hasSearched,
    isSearching,
    errorMessage,
    search,
    reset
  };
}

async function placeSearchErrorMessage(error: HTTPError): Promise<string> {
  try {
    const body = await error.response.json<unknown>();
    const parsed = placeSearchErrorSchema.safeParse(body);
    return parsed.success ? parsed.data.error : error.message;
  } catch (cause) {
    if (cause instanceof Error) {
      return cause.message;
    }
    return error.message;
  }
}
