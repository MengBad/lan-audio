use std::collections::BTreeSet;
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use anyhow::Context;
use if_addrs::{get_if_addrs, IfAddr};
use lan_audio_protocol::DiscoveryBeacon;
use lan_audio_protocol::{REVERSE_CONTROL_PORT, REVERSE_TCP_PORT};
use mdns_sd::{IfKind, ServiceDaemon, ServiceInfo};
use tokio::net::UdpSocket;
use tokio::sync::broadcast;
use tracing::{info, warn};
use uuid::Uuid;

#[derive(Debug, Clone)]
pub struct DiscoveryConfig {
    pub server_id: Uuid,
    pub server_name: String,
    pub bind_addr: SocketAddr,
    pub broadcast_addr: SocketAddr,
    pub ws_port: u16,
    pub udp_port: u16,
}

#[derive(Debug, Clone)]
pub struct MdnsServiceConfig {
    pub server_id: Uuid,
    pub server_name: String,
    pub ws_bind: SocketAddr,
    pub udp_port: u16,
    pub version: String,
    pub mode: String,
}

pub async fn run_discovery_broadcast(
    cfg: DiscoveryConfig,
    mut shutdown: broadcast::Receiver<()>,
) -> anyhow::Result<()> {
    let socket = UdpSocket::bind(cfg.bind_addr)
        .await
        .with_context(|| format!("bind discovery socket: {}", cfg.bind_addr))?;
    socket.set_broadcast(true)?;
    let targets = discovery_targets(cfg.broadcast_addr);
    let bind = socket.local_addr().unwrap_or(cfg.bind_addr);
    let targets_text = targets
        .iter()
        .map(ToString::to_string)
        .collect::<Vec<_>>()
        .join(", ");

    info!(
        bind = %bind,
        broadcast = %cfg.broadcast_addr,
        targets = %targets_text,
        "discovery broadcaster started"
    );

    loop {
        tokio::select! {
            _ = shutdown.recv() => {
                info!("discovery broadcaster stopping");
                return Ok(());
            }
            _ = tokio::time::sleep(Duration::from_secs(1)) => {
                let beacon = DiscoveryBeacon {
                    kind: "lan_audio_discovery_v1".to_string(),
                    server_id: cfg.server_id,
                    server_name: cfg.server_name.clone(),
                    ws_port: cfg.ws_port,
                    udp_port: cfg.udp_port,
                    reverse_channel_port: REVERSE_TCP_PORT,
                    control_channel_port: REVERSE_CONTROL_PORT,
                    ts_unix_ms: now_ms(),
                };
                match serde_json::to_vec(&beacon) {
                    Ok(payload) => {
                        for target in &targets {
                            if let Err(err) = socket.send_to(&payload, target).await {
                                warn!(error = %err, target = %target, "failed sending discovery beacon");
                            }
                        }
                    }
                    Err(err) => warn!(error = %err, "failed serialize discovery beacon"),
                }
            }
        }
    }
}

pub async fn run_mdns_registration(
    cfg: MdnsServiceConfig,
    mut shutdown: broadcast::Receiver<()>,
) -> anyhow::Result<()> {
    if cfg.ws_bind.ip().is_loopback() {
        info!("mDNS disabled for loopback-only WebSocket listener");
        return Ok(());
    }

    let service = mdns_service(&cfg)?;
    let fullname = service.get_fullname().to_owned();
    let daemon = ServiceDaemon::new().context("create mDNS service daemon")?;
    // Match advertisement sockets to the WebSocket listener. In particular, the
    // default IPv4 wildcard listener must not publish unusable AAAA records.
    match cfg.ws_bind.ip() {
        IpAddr::V4(ip) if ip.is_unspecified() => daemon.disable_interface(IfKind::IPv6),
        IpAddr::V6(ip) if ip.is_unspecified() => daemon.disable_interface(IfKind::IPv4),
        ip => {
            daemon.disable_interface(IfKind::All)?;
            daemon.enable_interface(IfKind::Addr(ip))
        }
    }
    .context("select mDNS interfaces matching the WebSocket listener")?;
    daemon.set_ip_check_interval(3).context("configure mDNS interface refresh")?;
    daemon.register(service).context("register LAN Audio mDNS service")?;
    info!(%fullname, port = cfg.ws_bind.port(), "mDNS advertisement enabled");

    let _ = shutdown.recv().await;
    // Send an mDNS goodbye before shutting down, so receivers do not keep a stopped sender.
    match daemon.unregister(&fullname) {
        Ok(status) => {
            let _ = tokio::time::timeout(Duration::from_secs(1), status.recv_async()).await;
        }
        Err(err) => warn!(error = %err, "unable to unregister mDNS service"),
    }
    daemon.shutdown().context("shutdown mDNS service daemon")?;
    Ok(())
}

fn mdns_service(cfg: &MdnsServiceConfig) -> anyhow::Result<ServiceInfo> {
    let txt = [
        ("version".to_string(), cfg.version.clone()),
        ("mode".to_string(), cfg.mode.clone()),
        ("udp_port".to_string(), cfg.udp_port.to_string()),
    ];
    // Start even without an address. mdns-sd monitors interface additions/removals
    // and refreshes records for address-auto services.
    Ok(ServiceInfo::new(
        "_lan-audio._tcp.local.",
        &mdns_instance_name(&cfg.server_name),
        &mdns_host_name(&cfg.server_name, cfg.server_id),
        "",
        cfg.ws_bind.port(),
        txt.as_slice(),
    )
    .context("create mDNS service info")?
    .enable_addr_auto())
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

pub type SharedDiscoveryConfig = Arc<DiscoveryConfig>;

fn mdns_instance_name(server_name: &str) -> String {
    let clean = server_name.trim();
    if clean.is_empty() {
        "LAN Audio".to_string()
    } else if clean.starts_with("LAN Audio @") {
        clean.to_string()
    } else {
        format!("LAN Audio @ {clean}")
    }
}

fn mdns_host_name(server_name: &str, server_id: Uuid) -> String {
    let mut host = server_name
        .chars()
        .map(|ch| {
            if ch.is_ascii_alphanumeric() || ch == '-' {
                ch.to_ascii_lowercase()
            } else {
                '-'
            }
        })
        .collect::<String>();
    while host.contains("--") {
        host = host.replace("--", "-");
    }
    let host = host.trim_matches('-');
    let host = if host.is_empty() { "lan-audio" } else { host };
    let short_host = host.chars().take(22).collect::<String>();
    format!("{}-{}.local.", short_host.trim_end_matches('-'), server_id.simple())
}

fn discovery_targets(default_target: SocketAddr) -> Vec<SocketAddr> {
    let mut targets = BTreeSet::new();
    targets.insert(default_target);

    if let Ok(interfaces) = get_if_addrs() {
        for iface in interfaces {
            let IfAddr::V4(v4) = iface.addr else {
                continue;
            };
            if v4.ip.is_loopback() {
                continue;
            }
            let broadcast = v4
                .broadcast
                .unwrap_or_else(|| directed_broadcast(v4.ip, v4.netmask));
            targets.insert(SocketAddr::new(
                IpAddr::V4(broadcast),
                default_target.port(),
            ));
        }
    }

    targets.into_iter().collect()
}

fn directed_broadcast(ip: Ipv4Addr, netmask: Ipv4Addr) -> Ipv4Addr {
    Ipv4Addr::from(u32::from(ip) | !u32::from(netmask))
}

#[cfg(test)]
mod tests {
    use super::{directed_broadcast, mdns_host_name, mdns_instance_name, mdns_service, MdnsServiceConfig};
    use uuid::Uuid;
    use std::net::Ipv4Addr;

    #[test]
    fn directed_broadcast_uses_ip_and_mask() {
        assert_eq!(
            directed_broadcast(
                Ipv4Addr::new(192, 168, 31, 44),
                Ipv4Addr::new(255, 255, 255, 0)
            ),
            Ipv4Addr::new(192, 168, 31, 255)
        );
        assert_eq!(
            directed_broadcast(Ipv4Addr::new(10, 0, 0, 18), Ipv4Addr::new(255, 255, 0, 0)),
            Ipv4Addr::new(10, 0, 255, 255)
        );
    }

    #[test]
    fn mdns_names_are_stable_and_readable() {
        assert_eq!(
            mdns_instance_name("Office PC"),
            "LAN Audio @ Office PC".to_string()
        );
        let id = Uuid::nil();
        assert_eq!(mdns_host_name("Office PC", id), format!("office-pc-{}.local.", id.simple()));
        assert_eq!(mdns_host_name("", id), format!("lan-audio-{}.local.", id.simple()));
        assert_ne!(mdns_host_name("Office PC", id), mdns_host_name("Office PC", Uuid::from_u128(1)));
        assert!(mdns_host_name(&"x".repeat(100), id).split('.').next().unwrap().len() <= 63);
    }

    #[test]
    fn mdns_service_waits_for_interface_and_tracks_address_changes() {
        let service = mdns_service(&MdnsServiceConfig {
            server_id: Uuid::nil(),
            server_name: "Office PC".to_string(),
            ws_bind: "0.0.0.0:8181".parse().unwrap(),
            udp_port: 8282,
            version: "2.0.0".to_string(),
            mode: "system".to_string(),
        }).unwrap();
        assert!(service.get_addresses().is_empty());
        assert!(service.is_addr_auto());
        assert_eq!(service.get_port(), 8181);
        assert_eq!(service.get_property_val_str("udp_port"), Some("8282"));
        assert_eq!(service.get_type(), "_lan-audio._tcp.local.");
    }
}
