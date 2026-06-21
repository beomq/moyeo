import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.8";
import { encode as encodeBase64Url } from "https://deno.land/std@0.168.0/encoding/base64url.ts";
import webpush from "npm:web-push";

// CORS Headers for API accessibility
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

// base64url encode 헬퍼 (JWT Claim 용)
function encodeB64Url(str: string): string {
  const encoder = new TextEncoder();
  return encodeBase64Url(encoder.encode(str));
}

// Google OAuth2 Access Token 획득 헬퍼 (FCM HTTP v1 API용)
async function getFcmAccessToken(serviceAccountJson: string): Promise<{ token: string; projectId: string }> {
  const account = JSON.parse(serviceAccountJson);
  const jwtHeader = { alg: "RS256", typ: "JWT" };
  const now = Math.floor(Date.now() / 1000);
  const jwtClaim = {
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    exp: now + 3600,
    iat: now,
  };

  const pemHeader = "-----BEGIN PRIVATE KEY-----";
  const pemFooter = "-----END PRIVATE KEY-----";
  const pemContents = account.private_key
    .replace(pemHeader, "")
    .replace(pemFooter, "")
    .replace(/\s+/g, "");
  
  const binaryDerString = atob(pemContents);
  const binaryDer = new Uint8Array(binaryDerString.length);
  for (let i = 0; i < binaryDerString.length; i++) {
    binaryDer[i] = binaryDerString.charCodeAt(i);
  }

  const cryptoKey = await crypto.subtle.importKey(
    "pkcs8",
    binaryDer.buffer,
    {
      name: "RSASSA-PKCS1-v1_5",
      hash: "SHA-256",
    },
    false,
    ["sign"]
  );

  const stringToSign = `${encodeB64Url(JSON.stringify(jwtHeader))}.${encodeB64Url(JSON.stringify(jwtClaim))}`;
  const encoder = new TextEncoder();
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    cryptoKey,
    encoder.encode(stringToSign)
  );

  const encodedSignature = encodeBase64Url(new Uint8Array(signature));
  const assertion = `${stringToSign}.${encodedSignature}`;

  const tokenResponse = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: {
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: assertion,
    }).toString(),
  });

  const tokenData = await tokenResponse.json();
  if (!tokenResponse.ok) {
    throw new Error(`FCM Token fetch failed: ${JSON.stringify(tokenData)}`);
  }
  return {
    token: tokenData.access_token,
    projectId: account.project_id,
  };
}

// FCM HTTP v1 전송 함수
async function sendFcmNotification(
  accessToken: string,
  projectId: string,
  deviceToken: string,
  title: string,
  body: string,
  url: string
): Promise<boolean> {
  const fcmUrl = `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`;
  
  const payload = {
    message: {
      token: deviceToken,
      notification: {
        title: title,
        body: body,
      },
      data: {
        url: url,
      },
      android: {
        notification: {
          click_action: "FLUTTER_NOTIFICATION_CLICK",
        },
      },
      apns: {
        payload: {
          aps: {
            category: "FLUTTER_NOTIFICATION_CLICK",
          },
        },
      },
    },
  };

  const response = await fetch(fcmUrl, {
    method: "POST",
    headers: {
      "Authorization": `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(payload),
  });

  if (!response.ok) {
    const errData = await response.json();
    console.error(`FCM send failed for token ${deviceToken.substring(0, 10)}...:`, errData);
    // 400 (Invalid token), 404 (Requested entity not found) or 410 (Unregistered) 이면 토큰 만료로 판단
    if (response.status === 400 || response.status === 404 || response.status === 410) {
      return false;
    }
    throw new Error(`FCM send server error status: ${response.status}`);
  }

  return true;
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const serviceAccountJson = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_KEY");
    
    // VAPID keys for Web Client fallback
    const vapidPublicKey = Deno.env.get("VAPID_PUBLIC_KEY")!;
    const vapidPrivateKey = Deno.env.get("VAPID_PRIVATE_KEY")!;
    const vapidSubject = Deno.env.get("VAPID_SUBJECT") || "mailto:contact@moyeo.io";

    if (vapidPublicKey && vapidPrivateKey) {
      webpush.setVapidDetails(vapidSubject, vapidPublicKey, vapidPrivateKey);
    }

    const supabase = createClient(supabaseUrl, supabaseServiceKey);
    const { userIds, title, body, url } = await req.json();

    if (!userIds || !Array.isArray(userIds) || userIds.length === 0) {
      return new Response(JSON.stringify({ error: "Missing or invalid userIds array" }), {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    // 대상 유저들의 푸시 구독 정보 조회
    const { data: subscriptions, error: queryError } = await supabase
      .from("push_subscriptions")
      .select("id, user_id, endpoint, p256dh, auth")
      .in("user_id", userIds);

    if (queryError) {
      throw queryError;
    }

    if (!subscriptions || subscriptions.length === 0) {
      return new Response(JSON.stringify({ message: "No active push subscriptions found for the targeted users", sent: 0 }), {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    // FCM OAuth2 Access Token 미리 캐싱
    let fcmAccessToken: string | null = null;
    let fcmProjectId: string | null = null;

    if (serviceAccountJson) {
      try {
        const credentials = await getFcmAccessToken(serviceAccountJson);
        fcmAccessToken = credentials.token;
        fcmProjectId = credentials.projectId;
      } catch (fcmTokenErr) {
        console.error("Failed to generate FCM access token:", fcmTokenErr);
      }
    }

    const pushPayload = JSON.stringify({
      title: title || "모여행 알림",
      body: body || "",
      icon: "/login_logo.png",
      data: {
        url: url || "/trips"
      }
    });

    // 모든 구독에 대하여 비동기 병렬 전송
    const results = await Promise.all(
      subscriptions.map(async (sub) => {
        // FCM 구독 여부 판별 (auth == 'fcm')
        const isFcm = sub.auth === "fcm";

        if (isFcm) {
          if (!fcmAccessToken || !fcmProjectId) {
            console.error(`Skipping FCM send for subscription ${sub.id} due to missing FCM credentials.`);
            return { id: sub.id, success: false, reason: "Missing credentials" };
          }
          try {
            const isSuccess = await sendFcmNotification(
              fcmAccessToken,
              fcmProjectId,
              sub.endpoint,
              title || "모여행 알림",
              body || "",
              url || "/trips"
            );

            if (!isSuccess) {
              console.log(`FCM token expired. Cleaning up subscription from DB: ${sub.id}`);
              await supabase.from("push_subscriptions").delete().eq("id", sub.id);
              return { id: sub.id, success: false, reason: "Expired token" };
            }
            return { id: sub.id, success: true };
          } catch (err: any) {
            console.error(`Failed to send FCM to subscription ${sub.id}:`, err);
            return { id: sub.id, success: false, error: err.message };
          }
        } else {
          // Web Push VAPID 전송 fallback
          if (!vapidPublicKey || !vapidPrivateKey) {
            return { id: sub.id, success: false, reason: "Missing VAPID credentials" };
          }
          const pushSubscription = {
            endpoint: sub.endpoint,
            keys: {
              p256dh: sub.p256dh,
              auth: sub.auth,
            },
          };

          try {
            await webpush.sendNotification(pushSubscription, pushPayload);
            return { id: sub.id, success: true };
          } catch (pushErr: any) {
            console.error(`Failed to send webpush notification to subscription ${sub.id}:`, pushErr);
            if (pushErr.statusCode === 410 || pushErr.statusCode === 404) {
              console.log(`Cleaning up expired subscription from DB: ${sub.id}`);
              await supabase.from("push_subscriptions").delete().eq("id", sub.id);
            }
            return { id: sub.id, success: false, statusCode: pushErr.statusCode };
          }
        }
      })
    );

    const successfulCount = results.filter((r) => r.success).length;

    return new Response(
      JSON.stringify({
        message: "Push notifications dispatched",
        total: subscriptions.length,
        sent: successfulCount,
        results,
      }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      }
    );
  } catch (err: any) {
    console.error("send-push Edge Function execution crash:", err);
    return new Response(JSON.stringify({ error: err.message }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
