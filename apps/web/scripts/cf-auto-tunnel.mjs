#!/usr/bin/env node
// cf-auto-tunnel.mjs — Otomatis buat Cloudflare Tunnel + Public Hostname (:3000) + DNS CNAME
// Pemakaian: node cf-auto-tunnel.mjs <domain> <cf_api_token> [origin_service]
// Output terakhir (stdout): CF_TUNNEL_TOKEN=<token>

const domain = (process.argv[2] || "").trim().replace(/^https?:\/\//, "").replace(/\/.*$/, "");
const apiToken = (process.argv[3] || process.env.CF_API_TOKEN || "").trim();
const service = (process.argv[4] || "http://127.0.0.1:3000").trim();

if (!domain || !apiToken) {
  console.error("Pemakaian: node cf-auto-tunnel.mjs <domain> <cf_api_token> [service]");
  process.exit(1);
}

const API = "https://api.cloudflare.com/client/v4";
async function cf(method, path, body) {
  const res = await fetch(`${API}${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${apiToken}`,
      "Content-Type": "application/json",
    },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || data.success === false) {
    const msg = (data.errors || []).map((e) => `${e.code ?? ""} ${e.message ?? ""}`.trim()).join("; ") || `HTTP ${res.status}`;
    throw new Error(`Cloudflare API ${method} ${path} gagal: ${msg}`);
  }
  return data.result;
}

async function findZone(fqdn) {
  const parts = fqdn.split(".");
  for (let i = 0; i <= parts.length - 2; i++) {
    const cand = parts.slice(i).join(".");
    const zones = await cf("GET", `/zones?name=${encodeURIComponent(cand)}&status=active`);
    if (Array.isArray(zones) && zones.length > 0) {
      return zones[0];
    }
  }
  throw new Error(`Zone aktif untuk domain '${fqdn}' tidak ditemukan di akun Cloudflare ini. Pastikan API Token punya izin Zone:Read & DNS:Edit.`);
}

async function main() {
  console.error(`[cf-auto] Mencari zone Cloudflare untuk ${domain} ...`);
  const zone = await findZone(domain);
  const zoneId = zone.id;
  const accountId = zone.account?.id;
  if (!accountId) throw new Error("Account ID tidak ditemukan dari zone Cloudflare.");
  console.error(`[cf-auto] Zone ditemukan: ${zone.name} (Account: ${accountId})`);

  const tunnelName = `velxid-${domain.replace(/[^a-zA-Z0-9-]/g, "-")}`.slice(0, 60);
  const existing = await cf("GET", `/accounts/${accountId}/cfd_tunnel?name=${encodeURIComponent(tunnelName)}&is_deleted=false`);
  let tunnel = Array.isArray(existing) && existing.length > 0 ? existing[0] : null;

  if (!tunnel) {
    console.error(`[cf-auto] Membuat tunnel baru '${tunnelName}' ...`);
    tunnel = await cf("POST", `/accounts/${accountId}/cfd_tunnel`, {
      name: tunnelName,
      config_src: "cloudflare",
    });
  } else {
    console.error(`[cf-auto] Menggunakan tunnel yang sudah ada: '${tunnelName}' (${tunnel.id})`);
  }

  const tunnelId = tunnel.id;

  console.error(`[cf-auto] Mengatur Public Hostname: ${domain} -> ${service} ...`);
  await cf("PUT", `/accounts/${accountId}/cfd_tunnel/${tunnelId}/configurations`, {
    config: {
      ingress: [
        { hostname: domain, service },
        { service: "http_status:404" },
      ],
    },
  });

  const cnameTarget = `${tunnelId}.cfargotunnel.com`;
  console.error(`[cf-auto] Mengatur DNS CNAME: ${domain} -> ${cnameTarget} (Proxied) ...`);
  const recs = await cf("GET", `/zones/${zoneId}/dns_records?name=${encodeURIComponent(domain)}`);
  const payload = {
    type: "CNAME",
    name: domain,
    content: cnameTarget,
    proxied: true,
    ttl: 1,
    comment: "Auto-managed by Velxid Panel",
  };
  if (Array.isArray(recs) && recs.length > 0) {
    await cf("PUT", `/zones/${zoneId}/dns_records/${recs[0].id}`, payload);
  } else {
    await cf("POST", `/zones/${zoneId}/dns_records`, payload);
  }

  const token = await cf("GET", `/accounts/${accountId}/cfd_tunnel/${tunnelId}/token`);
  if (typeof token !== "string" || !token) {
    throw new Error("Gagal mengambil token tunnel dari Cloudflare.");
  }

  console.error(`[cf-auto] SUKSES! Tunnel, Public Hostname (1 app), dan DNS CNAME sudah aktif otomatis.`);
  process.stdout.write(`CF_TUNNEL_TOKEN=${token}\n`);
}

main().catch((err) => {
  console.error(`[cf-auto] GAGAL: ${err?.message || err}`);
  process.exit(1);
});
