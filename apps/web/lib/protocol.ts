// Versi protokol panel ↔ daemon. Harus sama dengan protocolVersion di daemon/cmd/velxid-daemon/rpc.go.
// Bila node melaporkan versi lain (atau tidak mengenal perintah), panel meminta node diperbarui.
export const PROTOCOL_VERSION = 3;
