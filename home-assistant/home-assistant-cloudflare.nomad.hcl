/*
https://www.home-assistant.io/
https://www.home-assistant.io/common-tasks/container/

Cloudflare Tunnel Setup Notes:
1. Create a Tunnel:
   - In Cloudflare Zero Trust (Networking > Tunnels), create a Cloudflared tunnel
     and add a Public Hostname route pointing to http://192.168.40.11:8123.
   - Remove any existing A/AAAA DNS records for the domain (e.g. clare-home.com)
     so traffic routes through the tunnel instead of the home router's port 8123.

2. Tunnel Token (Nomad Variable):
   - Copy the base64 tunnel token (starts with "eyJ...") from Cloudflare's Docker
     connector install command — NOT the Tunnel ID UUID.
   - Store it in Nomad at path `nomad/jobs/home-assistant` under key `cf_tunnel_token`
     (referenced below via `.cf_tunnel_token.Value`).
   - `dns_servers` is set on the cloudflared task so Docker can resolve Cloudflare's
     tunnel endpoints without DNS timeouts.

3. DNS CNAME:
   - Ensure a Proxied (orange cloud) CNAME record exists for the hostname pointing to:
     <tunnel-id>.cfargotunnel.com

4. Home Assistant Trusted Proxies:
   - Configure trusted proxies in Settings > System > Network. 
     including `172.17.0.0/16` and `192.168.40.11`), and set your external URL in Home Assistant in the same location (if not already set)
     Without `trusted_proxies` Home Assistant returns HTTP 400 Bad Request over the tunnel.
     
*/

job "home-assistant" {
  datacenters = ["dc1"]
  type        = "service"

  constraint {
    attribute = "${attr.unique.network.ip-address}"
    value     = "192.168.40.11"
  }

  group "home-assistant" {
    count = 1

    network {
      port "http" {
        static = 8123
      }
    }

    task "home-assistant" {
      driver = "docker"

      config {
        image              = "ghcr.io/home-assistant/home-assistant"
        image_pull_timeout = "10m"
        ports              = ["http"]
        volumes            = ["/media/cluster/common/home-assistant/:/config/"]
      }

      resources {
        cpu    = 3000
        memory = 3000
      }
    }

    task "cloudflared" {
      driver = "docker"

      template {
        data        = <<EOF
TUNNEL_TOKEN={{ with nomadVar "nomad/jobs/home-assistant" }}{{ .cf_tunnel_token.Value }}{{ end }}
EOF
        destination = "secrets/cloudflared.env"
        env         = true
      }

      config {
        image       = "cloudflare/cloudflared:latest"
        args        = ["tunnel", "--no-autoupdate", "run"]
        dns_servers = ["1.1.1.1", "8.8.8.8"]
      }

      resources {
        cpu    = 200
        memory = 256
      }
    }
  }
}