// Sends a push notification for an announcement through Firebase Cloud Messaging topics.
// Called by the admin panel right after it saves an announcement:
//   supabase.functions.invoke('send-announcement', { body: { announcement_id } })
//
// Needs one secret, the Firebase service account JSON (Firebase console > Project settings >
// Service accounts > Generate new private key):
//   npx supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(cat service-account.json)"
//
// NOT YET RUN AGAINST A REAL FIREBASE PROJECT: test it once the project exists.
import { createClient } from "npm:@supabase/supabase-js@2";
import { JWT } from "npm:google-auth-library@9";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const authorization = req.headers.get("Authorization") ?? "";

  // Act as the caller to check they are an admin; row-level security does the rest.
  const asCaller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: authorization } },
  });
  const { data: isAdmin, error: adminError } = await asCaller.rpc("is_admin");
  if (adminError || isAdmin !== true) return json({ error: "admin only" }, 403);

  const { announcement_id } = await req.json().catch(() => ({}));
  if (typeof announcement_id !== "string") return json({ error: "announcement_id is required" }, 400);

  const service = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: announcement, error } = await service
    .from("announcements").select("id, title, body, course_id, sent_at").eq("id", announcement_id).maybeSingle();
  if (error) return json({ error: error.message }, 500);
  if (!announcement) return json({ error: "announcement not found" }, 404);
  if (announcement.sent_at) return json({ sent: false, reason: "already sent" });

  const raw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!raw) return json({ sent: false, reason: "push is not set up (FIREBASE_SERVICE_ACCOUNT is missing)" });
  const account = JSON.parse(raw);

  const { token } = await new JWT({
    email: account.client_email,
    key: account.private_key,
    scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
  }).getAccessToken();

  // Must match PushService in apps/student/lib/src/push.dart.
  const topic = announcement.course_id ? `course_${announcement.course_id}` : "all";
  const response = await fetch(`https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      message: {
        topic,
        notification: { title: announcement.title, body: announcement.body ?? "" },
        data: { announcement_id: announcement.id, course_id: announcement.course_id ?? "" },
      },
    }),
  });
  if (!response.ok) return json({ sent: false, reason: `Firebase said ${response.status}: ${await response.text()}` }, 502);

  await service.from("announcements").update({ sent_at: new Date().toISOString() }).eq("id", announcement.id);
  return json({ sent: true, topic });
});
