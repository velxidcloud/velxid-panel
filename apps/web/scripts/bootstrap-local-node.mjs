#!/usr/bin/env node
// Membuat Lokasi & Node lokal otomatis di database + menulis /etc/velxid/daemon.json
import { createHash, randomBytes } from "node:crypto";
import { existsSync, mkdirSync, writeFileSync } from "node:fs";
import { PrismaClient } from "@prisma/client";

const DAEMON_CFG = "/etc/velxid/daemon.json";

async function main() {
  if (existsSync(DAEMON_CFG)) {
    console.log("[velxid-node] /etc/velxid/daemon.json sudah ada — melewati pembuatan node lokal.");
    return;
  }

  const prisma = new PrismaClient();
  try {
    let loc = await prisma.location.findFirst({ orderBy: { createdAt: "asc" } });
    if (!loc) {
      loc = await prisma.location.create({
        data: { short: "local", description: "Node Utama (VPS Lokal)" },
      });
    }

    const existing = await prisma.node.findUnique({ where: { name: "Local Node" } });
    if (existing) {
      console.log("[velxid-node] Node 'Local Node' sudah ada di database.");
      return;
    }

    const tokenId = randomBytes(12).toString("base64url");
    const secret = randomBytes(32).toString("base64url");
    const tokenHash = createHash("sha256").update(secret).digest("hex");
    const fullToken = `${tokenId}.${secret}`;

    const node = await prisma.node.create({
      data: {
        name: "Local Node",
        description: "Node lokal otomatis (native tanpa Docker)",
        locationId: loc.id,
        memoryMb: 4096,
        memoryOverallocate: 0,
        diskMb: 20480,
        diskOverallocate: 0,
        uploadLimitMb: 200,
        tokenId,
        tokenHash,
      },
    });

    const ports = Array.from({ length: 11 }, (_, i) => 25565 + i);
    await prisma.allocation.createMany({
      data: ports.map((port) => ({ nodeId: node.id, ip: "0.0.0.0", port })),
      skipDuplicates: true,
    });

    mkdirSync("/etc/velxid", { recursive: true, mode: 0o755 });
    const panelPort = process.env.GATEWAY_PORT || "3000";
    const cfg = {
      panelUrl: `http://127.0.0.1:${panelPort}`,
      token: fullToken,
      dataDir: "/var/lib/velxid",
    };
    writeFileSync(DAEMON_CFG, JSON.stringify(cfg, null, 2) + "\n", { mode: 0o600 });
    console.log("[velxid-node] Node lokal 'Local Node' (port 25565-25575) & /etc/velxid/daemon.json berhasil dibuat.");
  } finally {
    await prisma.$disconnect();
  }
}

main().catch((e) => {
  console.error("[velxid-node] gagal bootstrap node lokal:", e?.message ?? e);
  process.exit(1);
});
