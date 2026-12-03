# VPC endpoints

A VPC endpoint is a private door from your VPC straight to an AWS service,
such as S3 or Systems Manager. Traffic never goes on the internet.

## Session Manager needs 3 Interface endpoints
1. ssm         – main Systems Manager service
2. ssmmessages – carries the terminal session
3. ec2messages – older message channel (optional with SSM Agent 3.3.40.0+, but recommended)

## Each Interface endpoint needs
- Subnets: AWS creates one network card (ENI) in each subnet,
  with a private IP from that subnet. Only one subnet per AZ.
  (Gateway endpoints for S3/DynamoDB don't create network cards.)
- A security group (vpc_endpoint_sg): allow inbound HTTPS 443
  from the VPC CIDR. This decides who can use the door.
- private_dns_enabled = true: the normal AWS address points to the private IP.
  The VPC must have enable_dns_support = true AND enable_dns_hostnames = true,
  or creating the endpoint fails with "Enabling private DNS requires...".

# Install SessionManager Plugin on your laptop
# Step 1: Check your chip
uname -m

# Step 2:
Offical Doc for installation 
https://docs.aws.amazon.com/systems-manager/latest/userguide/install-plugin-macos-overview.html

# Download the signed installer.
curl "https://s3.amazonaws.com/session-manager-downloads/plugin/latest/mac_arm64/session-manager-plugin.pkg" -o "session-manager-plugin.pkg"
# Run the install commands. If the command fails, verify that the /usr/local/bin folder exists. If it doesn't, create it and run the command again.
sudo installer -pkg session-manager-plugin.pkg -target /
sudo ln -s /usr/local/sessionmanagerplugin/bin/session-manager-plugin /usr/local/bin/session-manager-plugin

rm -rf session-manager-plugin.pkg

Terraform Outputs
Outputs:

instance_ids = {
  "instance01" = "i-0371d445e2cd00cdc"
  "instance02" = "i-02039008d636cca74"
  "instance03" = "i-063151766d16a25c1"
}
session_manager_commands = {
  "instance01" = "aws ssm start-session --target i-0371d445e2cd00cdc"
  "instance02" = "aws ssm start-session --target i-02039008d636cca74"
  "instance03" = "aws ssm start-session --target i-063151766d16a25c1"
}
session_manager_role_arn = "arn:aws:iam::xxxxxxxxxxxx:role/frontend-session-manager-role"
vpc_endpoints = {
  "ec2_messages" = "vpce-0fd58b99c6c166b46"
  "ssm" = "vpce-0ac790aa301a2140c"
  "ssm_messages" = "vpce-01fa6bfb9dc64ed9e"
}

To Connect to your private EC2 instances
To connect to private instance 01
$ aws ssm start-session --target i-0371d445e2cd00cdc

Starting session with SessionId: master-tf-admin-nbkijsobsgjl6vuoj8xd9aqtqi
$ ip addr
1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN group default qlen 1000
    link/loopback 00:00:00:00:00:00 brd 00:00:00:00:00:00
    inet 127.0.0.1/8 scope host lo
       valid_lft forever preferred_lft forever
    inet6 ::1/128 scope host noprefixroute 
       valid_lft forever preferred_lft forever
2: enX0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 9001 qdisc fq_codel state UP group default qlen 1000
    link/ether 06:ff:db:df:24:9d brd ff:ff:ff:ff:ff:ff
    inet 10.0.253.109/24 metric 100 brd 10.0.253.255 scope global dynamic enX0
       valid_lft 2120sec preferred_lft 2120sec
    inet6 fe80::4ff:dbff:fedf:249d/64 scope link 
       valid_lft forever preferred_lft forever
$ hostname
ip-10-0-253-25
uname -a
To connect to private instance 02
$ aws ssm start-session --target i-039a8df4d71a26720

Starting session with SessionId: sai@hellocloud.io-6fenrzlcba4qvag3ecg9gnipxi
$ 
$ 
$ ip addr
1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN group default qlen 1000
    link/loopback 00:00:00:00:00:00 brd 00:00:00:00:00:00
    inet 127.0.0.1/8 scope host lo
       valid_lft forever preferred_lft forever
    inet6 ::1/128 scope host noprefixroute 
       valid_lft forever preferred_lft forever
2: enX0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 9001 qdisc fq_codel state UP group default qlen 1000
    link/ether 06:09:dc:b6:8b:27 brd ff:ff:ff:ff:ff:ff
    inet 10.0.254.248/24 metric 100 brd 10.0.254.255 scope global dynamic enX0
       valid_lft 2494sec preferred_lft 2494sec
    inet6 fe80::409:dcff:feb6:8b27/64 scope link 
       valid_lft forever preferred_lft forever

# checking system is up and running 
systemctl status snap.amazon-ssm-agent.amazon-ssm-agent.service
systemctl list-units --type=service | grep -i ssm

# list every program running on the server, then show only the lines that mention "ssm."
ps aux | grep ssm

# stop 
sudo systemctl stop snap.amazon-ssm-agent.amazon-ssm-agent.service






# Session Manager: first successful connection

## Command
```bash
aws ssm start-session --target i-0371d445e2cd00cdc
```
- Connected with **no SSH key, no port 22, no public IP**.
- `SessionId: master-tf-admin-...` → session ID starts with the IAM user/role that started it
  (useful for auditing: who connected).

## 1. `ip addr`: the server's network cards
| Interface | What it is |
|---|---|
| `lo` (127.0.0.1) | Loopback: the server talking to itself. Every Linux machine has it. |
| `enX0` | The real network card = the EC2 **ENI** in my private subnet. |

Details of `enX0`:
- `inet 10.0.253.109/24` → **private IP** from my private subnet's range (/24 = 256 addresses).
- `link/ether 06:ff:db:df:24:9d` → **MAC address**. 2nd character `6` = locally administered,
  so it was generated by AWS, not made in a factory.
- `mtu 9001` → AWS supports "jumbo frames" (bigger packets) inside the VPC. Normal internet = 1500.
- `dynamic`, `valid_lft 2946sec` → the IP came from AWS DHCP and auto-renews. It stays
  the same for the life of the instance.
- `inet6 fe80::...` → IPv6 link-local only (works only on the local link). No public IPv6.

## 2. `hostname`: `ip-10-0-253-109`
- AWS's default hostname = the private IP with dashes.
- Works because the VPC has `enable_dns_hostnames = true`.

## 3. `uname -a`: OS and chip
- `7.0.0-1018-aws ... 24.04.1-Ubuntu` → Ubuntu 24.04 with the AWS-tuned kernel
  (from the Canonical AMI, owner 099720109477).
- `x86_64` → Intel/AMD chip, which matches the `amd64` AMI filter.

## 4. `ping www.google.com`: no internet (expected ✅)
- `PING www.google.com (142.251.154.119)` → **DNS works**: the name was looked up
  through the VPC's built-in DNS.
- No replies, it just hangs → **no internet access**: no internet gateway and no NAT.
- This proves the server is truly private. It can still reach SSM only because of
  the **VPC endpoints** (ssm, ssmmessages, ec2messages).
- Stop it with `Ctrl + C` (this stops the command, not the session).
- Leave the session with `exit`.

## What this proves
| Piece | Proof |
|---|---|
| IAM role + instance profile | Session started |
| VPC endpoints + their SG (443 inbound) | Session works with no internet |
| Private subnet | Private IP 10.0.253.109, ping to Google fails |
| VPC DNS on | Hostname and Google name lookup worked |