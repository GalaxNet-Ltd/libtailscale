// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

#include "tailscale.h"
#include <sys/socket.h>
#include <stdio.h>
#include <unistd.h>

// Functions exported by Go.
extern int TsnetNewServer();
extern int TsnetStart(int sd);
extern int TsnetUp(int sd);
extern int TsnetClose(int sd);
extern int TsnetForceRebind(int sd);
extern int TsnetErrmsg(int sd, char* buf, size_t buflen);
extern int TsnetDial(int sd, char *net, char *addr, int *connOut);
extern int TsnetDialWithTimeout(int sd, char* net, char* addr, int timeout_secs, int* connOut);
extern int TsnetSetDir(int sd, char* str);
extern int TsnetSetHostname(int sd, char* str);
extern int TsnetSetAuthKey(int sd, char* str);
extern int TsnetSetControlURL(int sd, char* str);
extern int TsnetSetEphemeral(int sd, int ephemeral);
extern int TsnetSetDisableLogTail(int sd, int disable_log_tail);
extern int TsnetSetLogFD(int sd, int fd);
extern int TsnetGetIps(int sd, char *buf, size_t buflen);
extern int TsnetGetRemoteAddr(int listener, int conn, char *buf, size_t buflen);
extern int TsnetListen(int sd, char* net, char* addr, int* listenerOut);
extern int TsnetAccept(int ld, int* connOut);
extern int TsnetLoopback(int sd, char* addrOut, size_t addrLen, char* proxyOut, char* localOut);
extern int TsnetRestartLoopbackIfNeeded(int sd, char* addrOut, size_t addrLen, char* proxyOut, char* localOut, int* restartedOut);
extern int TsnetEnableFunnelToLocalhostPlaintextHttp1(int sd, int localhostPort);
// NOVA_MOD:
extern void TsnetUpdateDefIf(char *defIf);

tailscale tailscale_new() {
	return TsnetNewServer();
}

int tailscale_start(tailscale sd) {
	return TsnetStart(sd);
}

int tailscale_up(tailscale sd) {
	return TsnetUp(sd);
}

int tailscale_close(tailscale sd) {
	return TsnetClose(sd);
}

int tailscale_force_rebind(tailscale sd) {
	return TsnetForceRebind(sd);
}

int tailscale_dial(tailscale sd, const char* network, const char* addr, tailscale_conn* conn_out) {
	return TsnetDial(sd, (char*)network, (char*)addr, (int*)conn_out);
}

int tailscale_dial_with_timeout(tailscale sd, const char* network, const char* addr, int timeout_secs, tailscale_conn* conn_out) {
	return TsnetDialWithTimeout(sd, (char*)network, (char*)addr, timeout_secs, (int*)conn_out);
}

int tailscale_listen(tailscale sd, const char* network, const char* addr, tailscale_listener* listener_out) {
	return TsnetListen(sd, (char*)network, (char*)addr, (int*)listener_out);
}

int tailscale_accept(tailscale_listener ld, tailscale_conn* conn_out) {
	return TsnetAccept(ld, (int*)conn_out);
}

int tailscale_getremoteaddr(tailscale_listener l, tailscale_conn conn, char* buf, size_t buflen) {
	return TsnetGetRemoteAddr(l, conn, buf, buflen);
}

int tailscale_getips(tailscale sd, char* buf, size_t buflen) {
	return TsnetGetIps(sd, buf, buflen);
}

int tailscale_set_dir(tailscale sd, const char* dir) {
	return TsnetSetDir(sd, (char*)dir);
}
int tailscale_set_hostname(tailscale sd, const char* hostname) {
	return TsnetSetHostname(sd, (char*)hostname);
}
int tailscale_set_authkey(tailscale sd, const char* authkey) {
	return TsnetSetAuthKey(sd, (char*)authkey);
}
int tailscale_set_control_url(tailscale sd, const char* control_url) {
	return TsnetSetControlURL(sd, (char*)control_url);
}
int tailscale_set_ephemeral(tailscale sd, int ephemeral) {
	return TsnetSetEphemeral(sd, ephemeral);
}
int tailscale_set_disable_log_tail(tailscale sd, int disable_log_tail) {
	return TsnetSetDisableLogTail(sd, disable_log_tail);
}
int tailscale_set_logfd(tailscale sd, int fd) {
	return TsnetSetLogFD(sd, fd);
}

int tailscale_loopback(tailscale sd, char* addr_out, size_t addrlen, char* proxy_cred_out, char* local_api_cred_out) {
	return TsnetLoopback(sd, addr_out, addrlen, proxy_cred_out, local_api_cred_out);
}

int tailscale_restart_loopback_if_needed(tailscale sd, char* addr_out, size_t addrlen, char* proxy_cred_out, char* local_api_cred_out, int* restarted_out) {
	// expose foreground loopback recovery to Swift without rebuilding the calling convention there.
	return TsnetRestartLoopbackIfNeeded(sd, addr_out, addrlen, proxy_cred_out, local_api_cred_out, restarted_out);
}

int tailscale_errmsg(tailscale sd, char* buf, size_t buflen) {
	return TsnetErrmsg(sd, buf, buflen);
}

int tailscale_enable_funnel_to_localhost_plaintext_http1(tailscale sd, int localhostPort) {
	return TsnetEnableFunnelToLocalhostPlaintextHttp1(sd, localhostPort);
}

// NOVA_MOD:
void tailscale_update_def_if(char *def_if) {
        return TsnetUpdateDefIf(def_if);
}

// NOVA_MOD: standalone, generation-scoped local-app proxy.
extern int TsnetLocalProxyStart(int port, int* id_out, int* port_out);
extern int TsnetLocalProxyRoute(int id, int node);
extern int TsnetLocalProxyStats(int id);
extern void TsnetLocalProxyStop(int id);
int tailscale_local_proxy_start(int port, int* id_out, int* port_out) { return TsnetLocalProxyStart(port, id_out, port_out); }
int tailscale_local_proxy_route(int id, tailscale node) { return TsnetLocalProxyRoute(id, node); }
int tailscale_local_proxy_stats(int id) { return TsnetLocalProxyStats(id); }
void tailscale_local_proxy_stop(int id) { TsnetLocalProxyStop(id); }

// NOVA_MOD: asynchronous in-process LocalAPI bridge.
extern int TsnetLocalAPIStart(int, char*, char*, void*, size_t, int, long long,
    tailscale_localapi_callback, uint64_t, uint64_t*);
extern void TsnetLocalAPICancel(uint64_t);
int tailscale_localapi_start(tailscale node, const char* method, const char* path,
    const void* body, size_t body_len, int timeout_ms, long long watch_mask,
    tailscale_localapi_callback callback, uint64_t context, uint64_t* operation_out) {
    return TsnetLocalAPIStart(node, (char*)method, (char*)path, (void*)body,
        body_len, timeout_ms, watch_mask, callback, context, operation_out);
}
void tailscale_localapi_cancel(uint64_t operation) { TsnetLocalAPICancel(operation); }
void tailscale_localapi_deliver(tailscale_localapi_callback callback, uint64_t context,
    int event, int status, const void* bytes, size_t length) {
    callback(context, event, status, bytes, length);
}
