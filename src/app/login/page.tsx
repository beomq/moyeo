import { redirect } from "next/navigation";
import { LoginScreen } from "@/components/LoginScreen";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export default async function LoginPage() {
  const supabase = await createSupabaseServerClient();
  if (supabase !== null) {
    const { data } = await supabase.auth.getUser();
    if (data.user !== null) {
      redirect("/trips");
    }
  }

  return <LoginScreen />;
}
