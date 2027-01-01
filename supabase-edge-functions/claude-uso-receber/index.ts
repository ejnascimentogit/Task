// claude-uso-receber: recebe do robô do GitHub o percentual usado da sessão e da semana do plano do Claude.
// Sem segredo próprio: quem chama prova quem é com o token de identidade (OIDC) que o GitHub dá a cada execução.
// Só aceita o workflow claude-uso.yml, na branch main, de um repositório cadastrado em claude_saldo.repositorio.
// Publicar com verify_jwt = false (a conferência é feita aqui). Só atualiza linhas existentes de claude_saldo.
import { createClient } from "jsr:@supabase/supabase-js@2";
import { createRemoteJWKSet, jwtVerify } from "npm:jose@5";

const EMISSOR = "https://token.actions.githubusercontent.com";
const PUBLICO = "taskfull-claude-uso";
const REPO = "ejnascimentogit/historico-claude";
const REPO_ID = "1414985971";
const WORKFLOW = `${REPO}/.github/workflows/claude-uso.yml@refs/heads/main`;
const chaves = createRemoteJWKSet(new URL(`${EMISSOR}/.well-known/jwks`));

const resposta = (status: number, corpo: unknown) =>
  new Response(JSON.stringify(corpo), { status, headers: { "Content-Type": "application/json" } });

const pct = (v: unknown) => typeof v === "number" && Number.isFinite(v) && v >= 0 && v <= 1000 ? Math.round(v * 10) / 10 : null;
const quando = (v: unknown) => typeof v === "number" && v > 1.7e9 && v < 4e9 ? new Date(v * 1000).toISOString() : null;

Deno.serve(async (req) => {
  if (req.method !== "POST") return resposta(405, { erro: "Use POST." });
  try {
    const token = (req.headers.get("Authorization") || "").replace(/^Bearer /, "");
    const { payload } = await jwtVerify(token, chaves, { issuer: EMISSOR, audience: PUBLICO, algorithms: ["RS256"] });
    if (payload.repository !== REPO || String(payload.repository_id) !== REPO_ID || payload.workflow_ref !== WORKFLOW ||
      !["schedule", "workflow_dispatch"].includes(String(payload.event_name))) throw new Error("origem");
  } catch (_) {
    return resposta(401, { erro: "Não autorizado." });
  }
  const b = await req.json().catch(() => null);
  const semana = pct(b?.semana_pct);
  if (semana == null) return resposta(400, { erro: "semana_pct inválido." });
  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data, error } = await sb.from("claude_saldo").update({
    semana_pct: semana, semana_reinicia: quando(b.semana_reinicia),
    sessao_pct: pct(b.sessao_pct), sessao_reinicia: quando(b.sessao_reinicia),
    uso_em: new Date().toISOString(),
  }).eq("repositorio", REPO).select("id");
  if (error) { console.error(error.message); return resposta(500, { erro: "Não foi possível gravar." }); }
  return resposta(data.length ? 200 : 404, { ok: data.length > 0, linhas: data.length });
});
