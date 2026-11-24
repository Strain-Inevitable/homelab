terraform {
  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.2"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.3"
    }
    vault = {
      source  = "hashicorp/vault"
      version = "~> 4.4"
    }
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.122.0"
    }
    tailscale = {
      source = "tailscale/tailscale"
      version = "~> 0.30.0"
    }
  }
}

provider "kubernetes" {
  config_path = "~/.kube/config"
}

provider "helm" {
  kubernetes = {
    config_path = "~/.kube/config"
  }
}

provider "vault" {

}

provider "proxmox" {
  endpoint  = var.prox_endpoint
  api_token = var.prox_api
  insecure  = true
}

provider "tailscale" {
  oauth_client_id     = var.tailscale_cid
  oauth_client_secret = var.tailscale_secret
}
