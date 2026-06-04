import { savePushSubscriptionAction, deletePushSubscriptionAction } from "@/app/actions";

// Converts raw VAPID Base64URL safe public key into byte array needed by PushManager
function urlBase64ToUint8Array(base64String: string): Uint8Array {
  const padding = "=".repeat((4 - (base64String.length % 4)) % 4);
  const base64 = (base64String + padding).replace(/-/g, "+").replace(/_/g, "/");
  const rawData = window.atob(base64);
  const outputArray = new Uint8Array(rawData.length);
  for (let i = 0; i < rawData.length; ++i) {
    outputArray[i] = rawData.charCodeAt(i);
  }
  return outputArray;
}

export type PushState = {
  readonly permission: NotificationPermission;
  readonly hasSubscription: boolean;
  readonly subscription: PushSubscription | null;
};

// Returns current browser notification permission and subscription details
export async function getPushSubscriptionState(): Promise<PushState> {
  if (
    typeof window === "undefined" ||
    !("serviceWorker" in navigator) ||
    !("PushManager" in window)
  ) {
    return { permission: "denied", hasSubscription: false, subscription: null };
  }

  const permission = Notification.permission;
  const registration = await navigator.serviceWorker.ready;
  const subscription = await registration.pushManager.getSubscription();

  return {
    permission,
    hasSubscription: subscription !== null,
    subscription
  };
}

// Prompts for browser permission and registers subscription in Supabase
export async function subscribeUserToPush(): Promise<boolean> {
  if (
    typeof window === "undefined" ||
    !("serviceWorker" in navigator) ||
    !("PushManager" in window)
  ) {
    console.warn("Web Push is not supported by this browser.");
    return false;
  }

  try {
    const permission = await Notification.requestPermission();
    if (permission !== "granted") {
      console.warn("Push notification permission was denied.");
      return false;
    }

    const registration = await navigator.serviceWorker.ready;
    const existingSubscription = await registration.pushManager.getSubscription();
    
    if (existingSubscription !== null) {
      // Re-save in case it's missing or out of sync in database
      const rawSub = existingSubscription.toJSON();
      const endpoint = rawSub.endpoint;
      const p256dh = rawSub.keys?.['p256dh'];
      const auth = rawSub.keys?.['auth'];

      if (endpoint && p256dh && auth) {
        await savePushSubscriptionAction({ endpoint, p256dh, auth });
      }
      return true;
    }

    let vapidPublicKey = process.env['NEXT_PUBLIC_VAPID_PUBLIC_KEY'];
    if (!vapidPublicKey) {
      // Fallback VAPID public key for instant client subscription
      vapidPublicKey = "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE2MMsBDee9_0964Y6DA8v5SJMX5XLQx0WX6WAGL-wc5Y8027I1QrNn77e3WbMC2GH-Z1mY9KCsnM473YliKDvBg";
    }

    const convertedKey = urlBase64ToUint8Array(vapidPublicKey);
    const subscription = await registration.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey: convertedKey as any
    });

    const rawSub = subscription.toJSON();
    const endpoint = rawSub.endpoint;
    const p256dh = rawSub.keys?.['p256dh'];
    const auth = rawSub.keys?.['auth'];

    if (!endpoint || !p256dh || !auth) {
      throw new Error("Malformed subscription object keys returned by the browser.");
    }

    await savePushSubscriptionAction({
      endpoint,
      p256dh,
      auth
    });

    return true;
  } catch (err) {
    console.error("Failed to subscribe user to Web Push:", err);
    return false;
  }
}

// Cancels the subscription and removes the device token from Supabase
export async function unsubscribeUserFromPush(): Promise<boolean> {
  if (typeof window === "undefined" || !("serviceWorker" in navigator)) {
    return false;
  }

  try {
    const registration = await navigator.serviceWorker.ready;
    const subscription = await registration.pushManager.getSubscription();

    if (subscription === null) {
      return true;
    }

    // Delete token in Supabase
    await deletePushSubscriptionAction(subscription.endpoint);

    // Unsubscribe from browser manager
    await subscription.unsubscribe();
    return true;
  } catch (err) {
    console.error("Failed to unsubscribe user from Web Push:", err);
    return false;
  }
}
