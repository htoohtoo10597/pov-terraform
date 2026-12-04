packer {
  required_plugins {
    amazon = {
      version = ">= 1.2.8"
      source  = "github.com/hashicorp/amazon"
    }
  }
}

locals {
  ts = formatdate("YYYYMMDDhhmmss", timestamp())
}

source "amazon-ebs" "ubuntu-image" {
  region        = var.aws_region
  instance_type = var.aws_instance_type
  source_ami_filter {
    filters = {
      virtualization-type = "hvm"
      name                = "ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"
      root-device-type    = "ebs"
    }
    owners      = ["099720109477"]
    most_recent = true
  }
  communicator = "ssh"
  ssh_username = "ubuntu"
}

build {
  source "amazon-ebs.ubuntu-image" {
    name     = "customer"
    ami_name = "${var.owner}-fake-customer-${local.ts}"
    tags     = { Name = "${var.owner}-fake-customer", Service = "customer", Owner = var.owner }
  }
  source "amazon-ebs.ubuntu-image" {
    name     = "account"
    ami_name = "${var.owner}-fake-account-${local.ts}"
    tags     = { Name = "${var.owner}-fake-account", Service = "account", Owner = var.owner }
  }
  source "amazon-ebs.ubuntu-image" {
    name     = "statement"
    ami_name = "${var.owner}-fake-statement-${local.ts}"
    tags     = { Name = "${var.owner}-fake-statement", Service = "statement", Owner = var.owner }
  }

  # (a) remove SSM agent
  provisioner "shell" {
    inline = [
      "sleep 10",
      "sudo snap remove amazon-ssm-agent"
    ]
  }

  # (b) upload the systemd file
  provisioner "file" {
    source      = "fake-service.service"
    destination = "/tmp/fake-service.service"
  }

  # (c) install fake-service and enable it
  provisioner "shell" {
    inline_shebang   = "/bin/bash -e"
    environment_vars = ["FAKE_SERVICE_VERSION=${var.fake_service_version}"]
    inline = [
      "set -euo pipefail",
      "sudo apt-get update -y",
      "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y unzip curl",
      "curl -fsSL -o /tmp/fake-service.zip https://github.com/nicholasjackson/fake-service/releases/download/$${FAKE_SERVICE_VERSION}/fake_service_linux_amd64.zip",
      "mkdir -p /tmp/fake-service && unzip -o /tmp/fake-service.zip -d /tmp/fake-service",
      "sudo install -m 0755 /tmp/fake-service/fake-service /usr/local/bin/fake-service",
      "sudo useradd --system --no-create-home --shell /usr/sbin/nologin fakeservice || true",
      "sudo mv /tmp/fake-service.service /etc/systemd/system/fake-service.service",
      "sudo chown root:root /etc/systemd/system/fake-service.service",
      "sudo chmod 644 /etc/systemd/system/fake-service.service",
      "sudo systemctl daemon-reload",
      "sudo systemctl enable fake-service"
    ]
  }

  # (d) give each AMI its own identity: customer -> account -> statement
  provisioner "shell" {
    inline_shebang = "/bin/bash -e"
    environment_vars = [
      "SERVICE_NAME=${source.name}",
      "DOMAIN=${var.upstream_domain}"
    ]
    inline = [
      "set -euo pipefail",
      "case \"$SERVICE_NAME\" in customer) UP=\"http://account.$DOMAIN:9090\" ;; account) UP=\"http://statement.$DOMAIN:9090\" ;; *) UP=\"\" ;; esac",
      "sudo mkdir -p /etc/systemd/system/fake-service.service.d",
      "printf '[Service]\\nEnvironment=\"NAME=%s\"\\nEnvironment=\"MESSAGE=Hello from %s\"\\nEnvironment=\"UPSTREAM_URIS=%s\"\\n' \"$SERVICE_NAME\" \"$SERVICE_NAME\" \"$UP\" | sudo tee /etc/systemd/system/fake-service.service.d/override.conf",
      "sudo systemctl daemon-reload",
      "sudo systemctl restart fake-service",
      "sleep 3",
      "curl -sf localhost:9090/health || (sudo journalctl -u fake-service --no-pager -n 50; exit 1)"
    ]
  }
}