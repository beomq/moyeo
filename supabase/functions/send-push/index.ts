import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.8";
import webpush from "npm:web-push";

// CORS Headers for API accessibility
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

serve(async (req) => {
  // CORS Preflight request handling
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    // Initialize credentials from system env
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const vapidPublicKey = Deno.env.get("VAPID_PUBLIC_KEY")!;
    const vapidPrivateKey = Deno.env.get("VAPID_PRIVATE_KEY")!;
    const vapidSubject = Deno.env.get("VAPID_SUBJECT") || "mailto:contact@moyeo.io";

    if (!vapidPublicKey || !vapidPrivateKey) {
      throw new Error("VAPID keys are missing in Edge Function environment variables.");
    }

    // Set VAPID identifiers for outgoing push headers
    webpush.setVapidDetails(vapidSubject, vapidPublicKey, vapidPrivateKey);

    // Initialize elevated Supabase admin client to access push_subscriptions
    const supabase = createClient(supabaseUrl, supabaseServiceKey);

    // Parse incoming payload constraints
    const { userIds, title, body, url } = await req.json();

    if (!userIds || !Array.isArray(userIds) || userIds.length === 0) {
      return new Response(JSON.stringify({ error: "Missing or invalid userIds array" }), {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    // Query matching subscription keys for targeted users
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

    // Define standard notification structure client SW understands
    const pushPayload = JSON.stringify({
      title: title || "모여행 알림",
      body: body || "",
      icon: "/login_logo.png",
      data: {
        url: url || "/trips"
      }
    });

    // Execute concurrently for all user subscriptions
    const results = await Promise.all(
      subscriptions.map(async (sub) => {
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
          
          // Auto-cleanup expired/invalid subscription tokens to maintain db hygiene (410 Gone / 404 Not Found)
          if (pushErr.statusCode === 410 || pushErr.statusCode === 404) {
            console.log(`Cleaning up expired subscription from DB: ${sub.id}`);
            await supabase.from("push_subscriptions").delete().eq("id", sub.id);
          }
          return { id: sub.id, success: false, statusCode: pushErr.statusCode };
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
