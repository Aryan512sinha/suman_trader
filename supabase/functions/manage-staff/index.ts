import { createClient } from "npm:@supabase/supabase-js@2.95.3";

const emailFor = (username: string) => `${username}@sumantraders.app`;
const json = (body: unknown, status = 200) => Response.json(body, { status });
const error = (code: string, status: number) => json({ error: code }, status);
const text = (value: unknown) => typeof value === "string" ? value.trim() : "";

Deno.serve(async (request) => {
  if (request.method !== "POST") return error("method_not_allowed", 405);
  const token = request.headers.get("Authorization")?.match(/^Bearer\s+(\S+)$/i)?.[1];
  if (!token) return error("not_signed_in", 401);
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !key) return error("server_not_configured", 503);
  const client = createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    const { data: auth, error: authError } = await client.auth.getUser(token);
    if (authError || !auth.user) return error("not_signed_in", 401);
    const { data: caller, error: callerError } = await client.from("profiles")
      .select("role,disabled,deleted_at").eq("id", auth.user.id).maybeSingle();
    if (callerError) return error("profile_lookup_failed", 503);
    if (caller?.role !== "admin" || caller.disabled || caller.deleted_at) {
      return error("admin_only", 403);
    }

    let body: Record<string, unknown>;
    try {
      body = await request.json();
      if (!body || typeof body !== "object" || Array.isArray(body)) {
        return error("invalid_request", 400);
      }
    } catch {
      return error("invalid_request", 400);
    }
    const action = body.action;
    if (!["create", "edit", "delete", "set_disabled", "reset_password"].includes(String(action))) {
      return error("unknown_action", 400);
    }
    const userId = text(body.user_id);
    let target;
    if (action !== "create") {
      if (!/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(userId)) {
        return error("not_a_staff_account", 400);
      }
      const { data, error: lookupError } = await client.from("profiles")
        .select("username, display_name, disabled, deleted_at")
        .eq("role", "staff").eq("id", userId).maybeSingle();
      if (lookupError) return error("profile_lookup_failed", 503);
      if (!data || data.deleted_at) return error("not_a_staff_account", 404);
      target = data;
    }
    if (action === "delete" || action === "set_disabled") {
      if (action === "set_disabled" && typeof body.disabled !== "boolean") {
        return error("invalid_request", 400);
      }
      const disabled = action === "delete" || body.disabled === true;
      // Remove data access first. A failed ban leaves the account disabled.
      if (disabled) {
        const { error: disableError } = await client.from("profiles")
          .update({ disabled: true }).eq("id", userId).eq("role", "staff");
        if (disableError) return error("profile_update_failed", 503);
      }
      const { error: banError } = await client.auth.admin.updateUserById(userId, {
        ban_duration: disabled ? "876000h" : "none",
      });
      if (banError) return error("auth_update_failed", 503);
      const { error: profileError } = await client.from("profiles")
        .update(action === "delete"
          ? { disabled: true, deleted_at: new Date().toISOString() }
          : { disabled }).eq("id", userId).eq("role", "staff").is("deleted_at", null);
      return profileError ? error("profile_update_failed", 503) : json({ ok: true });
    }

    const password = typeof body.password === "string" ? body.password : "";
    if ((action !== "edit" || password !== "") && password.length < 6) {
      return error("weak_password", 400);
    }
    if (action === "reset_password") {
      const { error: resetError } = await client.auth.admin.updateUserById(userId, { password });
      return resetError ? error("auth_update_failed", 503) : json({ ok: true });
    }
    const username = text(body.username).toLowerCase();
    const displayName = text(body.display_name);
    if (!/^[a-z0-9._-]{3,20}$/.test(username)) return error("bad_username", 400);
    if (displayName.length > 80) return error("bad_display_name", 400);
    const { data: duplicate, error: duplicateError } = await client.from("profiles")
      .select("id").eq("username", username).maybeSingle();
    if (duplicateError) return error("profile_lookup_failed", 503);
    if (duplicate && duplicate.id !== userId) return error("username_taken", 409);

    if (action === "create") {
      const { data, error: createError } = await client.auth.admin.createUser({
        email: emailFor(username), password, email_confirm: true,
      });
      if (createError || !data.user) {
        return createError?.code === "email_exists" || createError?.code === "user_already_exists"
          ? error("username_taken", 409)
          : error("auth_create_failed", 503);
      }
      const { error: insertError } = await client.from("profiles").insert({
        id: data.user.id, username, display_name: displayName || null,
        role: "staff", disabled: false,
      });
      if (insertError) {
        const { error: cleanupError } = await client.auth.admin.deleteUser(data.user.id);
        if (cleanupError) console.error("staff create compensation failed");
        return insertError.code === "23505" ? error("username_taken", 409)
          : error("profile_update_failed", 503);
      }
      return json({ ok: true, user_id: data.user.id });
    }

    if (!target) return error("not_a_staff_account", 404);
    // Reserve the new username before changing Auth so concurrent adds see it.
    const { data: updated, error: updateError } = await client.from("profiles")
      .update({ username, display_name: displayName || null })
      .eq("id", userId).eq("role", "staff").eq("username", target.username)
      .is("deleted_at", null).select("id").maybeSingle();
    if (updateError?.code === "23505") return error("username_taken", 409);
    if (updateError || !updated) return error("profile_update_failed", 503);
    if (target.username !== username || password) {
      const { error: editError } = await client.auth.admin.updateUserById(userId, {
        ...(target.username !== username ? { email: emailFor(username), email_confirm: true } : {}),
        ...(password ? { password } : {}),
      });
      if (editError) {
        const { error: rollbackError } = await client.from("profiles")
          .update({ username: target.username, display_name: target.display_name })
          .eq("id", userId).eq("username", username).is("deleted_at", null);
        if (rollbackError) console.error("staff edit compensation failed");
        return editError.code === "email_exists" ? error("username_taken", 409)
          : error("auth_update_failed", 503);
      }
    }
    return json({ ok: true });
  } catch {
    return error("server_error", 500);
  }
});
