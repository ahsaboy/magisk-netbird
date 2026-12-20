export function firstValue(object, keys) {
  for (const key of keys) {
    if (object && object[key] !== undefined && object[key] !== null && object[key] !== "") return object[key];
  }
  return "-";
}

export function connectionValue(value) {
  if (value && typeof value === "object") {
    if (typeof value.connected === "boolean") return value.connected ? "Connected" : "Disconnected";
    return firstValue(value, ["state", "status", "value"]);
  }
  if (typeof value === "boolean") return value ? "Connected" : "Disconnected";
  return value ?? "-";
}

export function daemonValue(data) {
  const value = firstValue(data, ["daemonStatus", "daemonState", "daemon"]);
  const normalized = String(value && typeof value === "object" ? firstValue(value, ["state", "status", "value"]) : value).toLowerCase();
  // netbird's daemonStatus reports the CONNECTION state (Connected /
  // Disconnected / NeedsLogin / ...) while the daemon process is alive.
  // Only the module's own envelope ({"daemon":"stopped"}, errno 1) or a
  // literal false means the process itself is down.
  if (value === false) return "stopped";
  if (value === true) return "running";
  if (normalized === "-" || ["stopped", "down", "offline"].includes(normalized)) return "stopped";
  return "running";
}

export function connectionState(data) {
  const value = firstValue(data, ["daemonStatus", "daemonState", "daemon"]);
  const normalized = String(value && typeof value === "object" ? firstValue(value, ["state", "status", "value"]) : value).toLowerCase();
  if (value === true || value === false) return "-";
  if (normalized.includes("disconnected")) return "disconnected";
  if (normalized.includes("connecting")) return "connecting";
  if (normalized.includes("login")) return "needs-login";
  if (normalized.includes("connected")) return "connected";
  return "-";
}

export function collectPeers(value, output = [], seen = new Set()) {
  if (!value || typeof value !== "object" || seen.has(value)) return output;
  seen.add(value);
  if (Array.isArray(value)) value.forEach((item) => collectPeers(item, output, seen));
  else {
    if ((value.status || value.state) && (value.fqdn || value.netbirdIp)) output.push(value);
    Object.values(value).forEach((item) => collectPeers(item, output, seen));
  }
  return output;
}

export function formatBytes(value) {
  if (value === null || value === undefined || value === "" || value === "-") return "-";
  if (typeof value === "string" && !/^\d+(?:\.\d+)?$/.test(value.trim())) return value;
  const bytes = Number(value);
  if (!Number.isFinite(bytes) || bytes < 0) return String(value);
  if (bytes < 1024) return `${Math.round(bytes)} B`;
  const units = ["KB", "MB", "GB", "TB"];
  let amount = bytes;
  let unit = "B";
  for (const next of units) {
    amount /= 1024;
    unit = next;
    if (amount < 1024 || next === "TB") break;
  }
  const digits = amount >= 100 ? 0 : amount >= 10 ? 1 : 2;
  return `${amount.toFixed(digits).replace(/\.0+$|(?<=\.\d)0+$/, "")} ${unit}`;
}

export function statusModel(data) {
  const peers = collectPeers(data);
  const peerSummary = data?.peers && !Array.isArray(data.peers) ? data.peers : {};
  const total = firstValue(peerSummary, ["total", "count"]);
  const connected = firstValue(peerSummary, ["connected", "connectedCount"]);
  const fallbackConnected = peers.filter((peer) => String(firstValue(peer, ["status", "state"])).toLowerCase().includes("connected")).length;
  const managementSection = data?.management && typeof data.management === "object" ? data.management : {};
  const managementUrl = firstValue(managementSection, ["url", "URL"]);
  return {
    daemon: daemonValue(data),
    connection: connectionState(data),
    fqdn: firstValue(data, ["fqdn", "hostname"]),
    ip: firstValue(data, ["netbirdIp", "netbirdIPv4", "netbirdIpv4"]),
    ipv6: firstValue(data, ["netbirdIpV6", "netbirdIPv6", "netbirdIpv6"]),
    management: connectionValue(firstValue(data, ["management", "managementState"])),
    managementUrl: managementUrl !== "-" ? managementUrl : firstValue(data, ["managementUrl", "managementURL", "management_url"]),
    signal: connectionValue(firstValue(data, ["signal", "signalState"])),
    interfaceType: firstValue(data, ["interfaceType", "interface"]),
    port: firstValue(data, ["wireguardPort", "wireguard_port"]),
    version: firstValue(data, ["daemonVersion", "version"]),
    total: total !== "-" ? total : (peers.length || "-"),
    connected: connected !== "-" ? connected : (peers.length ? fallbackConnected : "-"),
    peers
  };
}

export function parseNetworks(text) {
  const networks = [];
  let current = null;
  for (const rawLine of String(text ?? "").split(/\r?\n/)) {
    const line = rawLine.trim();
    const idMatch = line.match(/^[-*]\s+ID:\s*(\S+)/i);
    if (idMatch) {
      if (current) networks.push(current);
      current = { id: idMatch[1], network: "-", domains: "-", resolvedIps: "-", status: "-" };
      continue;
    }
    if (!current) continue;
    const networkMatch = line.match(/^Network:\s*(.+)$/i);
    if (networkMatch) current.network = networkMatch[1].trim();
    const domainsMatch = line.match(/^Domains?:\s*(.+)$/i);
    if (domainsMatch) current.domains = domainsMatch[1].trim();
    const resolvedMatch = line.match(/^Resolved IPs?:\s*(.+)$/i);
    if (resolvedMatch) current.resolvedIps = resolvedMatch[1].trim();
    const statusMatch = line.match(/^Status:\s*(.+)$/i);
    if (statusMatch) current.status = statusMatch[1].trim();
  }
  if (current) networks.push(current);
  return networks;
}
