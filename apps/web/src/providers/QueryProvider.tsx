"use client";

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useLayoutEffect,
  useMemo,
  useState,
  useSyncExternalStore,
} from "react";
import {
  QueryClient,
  QueryClientProvider,
  useQueryClient,
} from "@tanstack/react-query";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import {
  createViewerIdentityCoordinator,
  logoutAfterClearingQueryCache,
  parseViewerId,
} from "@/lib/workspaceIdentity";
import type {
  ViewerIdentityCoordinator,
  ViewerIdentitySnapshot,
  ViewerId,
} from "@/lib/workspaceIdentity";

type ViewerIdentityContextValue = {
  readonly coordinator: ViewerIdentityCoordinator;
  readonly snapshot: ViewerIdentitySnapshot;
};

const ViewerIdentityContext = createContext<ViewerIdentityContextValue | null>(null);

export class ViewerIdentityProviderError extends Error {
  constructor() {
    super("viewer identity provider is required");
    this.name = "ViewerIdentityProviderError";
  }
}

export function useViewerIdentity(): ViewerIdentityContextValue {
  const value = useContext(ViewerIdentityContext);
  if (value === null) {
    throw new ViewerIdentityProviderError();
  }
  return value;
}

export function useCurrentViewerId(): ViewerId {
  const { snapshot } = useViewerIdentity();
  if (snapshot.viewerId === null) {
    throw new ViewerIdentityProviderError();
  }
  return snapshot.viewerId;
}

class BrowserSignOutError extends Error {
  constructor(readonly causeMessage: string) {
    super(`browser signout failed: ${causeMessage}`);
    this.name = "BrowserSignOutError";
  }
}

export function useViewerLogout(): () => Promise<void> {
  const queryClient = useQueryClient();
  return useCallback(async () => {
    await logoutAfterClearingQueryCache({
      queryClient,
      signOut: async () => {
        const supabase = createSupabaseBrowserClient();
        if (supabase === null) {
          return;
        }
        const { error } = await supabase.auth.signOut();
        if (error !== null) {
          throw new BrowserSignOutError(error.message);
        }
      },
      hardNavigate: () => {
        window.location.assign("/login");
      },
    });
  }, [queryClient]);
}

type QueryProviderProps = {
  readonly children: React.ReactNode;
  readonly initialViewerId: ViewerId | null;
};

export function QueryProvider({ children, initialViewerId }: QueryProviderProps) {
  const [client] = useState(
    () =>
      new QueryClient({
        defaultOptions: {
          queries: {
            staleTime: 5 * 60 * 1000,
            gcTime: 60 * 60 * 1000,
          },
        },
      })
  );
  const [coordinator] = useState(() =>
    createViewerIdentityCoordinator(client, initialViewerId),
  );
  const snapshot = useSyncExternalStore(
    coordinator.subscribe,
    coordinator.snapshot,
    coordinator.snapshot,
  );
  useEffect(() => {
    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      return;
    }
    const { data } = supabase.auth.onAuthStateChange((_event, session) => {
      coordinator.transition(parseViewerId(session?.user.id));
    });
    return () => {
      data.subscription.unsubscribe();
    };
  }, [coordinator]);
  const contextValue = useMemo(
    () => ({ coordinator, snapshot }),
    [coordinator, snapshot],
  );
  return (
    <QueryClientProvider client={client}>
      <ViewerIdentityContext.Provider value={contextValue}>
        {children}
      </ViewerIdentityContext.Provider>
    </QueryClientProvider>
  );
}

type ViewerIdentityBoundaryProps = {
  readonly children: React.ReactNode;
  readonly viewerId: ViewerId;
};

export function ViewerIdentityBoundary({
  children,
  viewerId,
}: ViewerIdentityBoundaryProps) {
  const { coordinator, snapshot } = useViewerIdentity();
  useLayoutEffect(() => {
    coordinator.transition(viewerId);
  }, [coordinator, viewerId]);
  return snapshot.viewerId === viewerId ? children : null;
}
