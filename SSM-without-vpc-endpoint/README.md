# Outputs:
instance_ids = {
  "instance01" = "i-0e2e0e06d2e0b8979"
  "instance02" = "i-0a209eb4e0d9ff9e5"
}
session_manager_commands = {
  "instance01" = "aws ssm start-session --target i-0e2e0e06d2e0b8979"
  "instance02" = "aws ssm start-session --target i-0a209eb4e0d9ff9e5"
}

# To Connect to your private EC2 instances

# To connect to private instance 01
$ aws ssm start-session --target i-0e2e0e06d2e0b8979
$ ip addr
1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN group default qlen 1000
    link/loopback 00:00:00:00:00:00 brd 00:00:00:00:00:00
    inet 127.0.0.1/8 scope host lo
       valid_lft forever preferred_lft forever
    inet6 ::1/128 scope host noprefixroute 
       valid_lft forever preferred_lft forever
2: enX0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 9001 qdisc fq_codel state UP group default qlen 1000
    link/ether 06:ff:e4:56:07:b9 brd ff:ff:ff:ff:ff:ff
    inet 10.0.201.70/24 metric 100 brd 10.0.201.255 scope global dynamic enX0
       valid_lft 2747sec preferred_lft 2747sec
    inet6 fe80::4ff:e4ff:fe56:7b9/64 scope link 
       valid_lft forever preferred_lft forever

$ hostname
ip-10-0-201-70

# To connect to private instance 02
$ aws ssm start-session --target i-0a209eb4e0d9ff9e5
$ ip addr
1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN group default qlen 1000
    link/loopback 00:00:00:00:00:00 brd 00:00:00:00:00:00
    inet 127.0.0.1/8 scope host lo
       valid_lft forever preferred_lft forever
    inet6 ::1/128 scope host noprefixroute 
       valid_lft forever preferred_lft forever
2: enX0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 9001 qdisc fq_codel state UP group default qlen 1000
    link/ether 02:ff:d3:55:41:b7 brd ff:ff:ff:ff:ff:ff
    inet 10.0.202.201/24 metric 100 brd 10.0.202.255 scope global dynamic enX0
       valid_lft 2335sec preferred_lft 2335sec
    inet6 fe80::ff:d3ff:fe55:41b7/64 scope link 
       valid_lft forever preferred_lft forever

$ hostname

# Session Manager troubleshooting runbook (NAT version, no VPC endpoints)

Road the SSM Agent takes:
EC2 (private subnet) → private route table (0.0.0.0/0 → NAT) → NAT gateway + EIP (public subnet)
→ public route table (0.0.0.0/0 → IGW) → internet gateway → ssm.<region>.amazonaws.com

## Step 1: am I ready?
```bash
aws sts get-caller-identity          # my AWS login works
session-manager-plugin --version     # plugin installed (>= 1.1.23.0)
aws configure get region             # default region = where the instance is
```
✅ Good: account + ARN shown, plugin version shown, region = ap-southeast-1
❌ Fix: `aws sso login` / reinstall plugin / add `--region $REGION` to commands

## Step 2: Is the instance running?
```bash
aws ec2 describe-instances --instance-ids $ID --region $REGION \
  --query 'Reservations[].Instances[].[State.Name,InstanceType,PrivateIpAddress,SubnetId]' --output table
```
✅ Good: `running`, private IP in a **private** subnet range (e.g. 10.0.201.x)
❌ Fix: `stopped` → `aws ec2 start-instances --instance-ids $ID`
❌ Fix: IP in a **public** subnet with no public IP → move instance to a private subnet

## Step 3: Is the SSM Agent running inside? (no login needed)
```bash
aws ec2 get-console-output --instance-id $ID --region $REGION --output text | grep -i ssm | tail -5
```
(`--latest` only works on Nitro types like t3, not t2)
✅ Good: `Amazon SSM Agent vX.X.X is running`
❌ Fix: empty → wait a few minutes (log updates slowly) or reboot; check the AMI has the agent

## Step 4: Does Systems Manager see the agent?
```bash
aws ssm describe-instance-information --region $REGION \
  --query 'InstanceInformationList[].[InstanceId,PingStatus,AgentVersion,LastPingDateTime]' --output table
```
✅ Good: instance listed, `Online`
❌ `ConnectionLost` → worked before, now network broken → Steps 6–8
❌ Not listed → never connected → Steps 5–8

## Step 5: Instance profile + role permission (the badge)
```bash
aws ec2 describe-instances --instance-ids $ID --region $REGION \
  --query 'Reservations[].Instances[].IamInstanceProfile.Arn' --output text

PROFILE=<profile-name-from-arn>
ROLE=$(aws iam get-instance-profile --instance-profile-name $PROFILE \
  --query 'InstanceProfile.Roles[].RoleName' --output text)
aws iam list-attached-role-policies --role-name $ROLE --output table
```
✅ Good: profile ARN shown, role contains `AmazonSSMManagedInstanceCore`
❌ Fix: `None` → add `iam_instance_profile` to aws_instance; missing policy → attach it

## Step 6: Private subnet route → NAT
```bash
SUBNET=$(aws ec2 describe-instances --instance-ids $ID --region $REGION \
  --query 'Reservations[].Instances[].SubnetId' --output text)
aws ec2 describe-route-tables --region $REGION --filters Name=association.subnet-id,Values=$SUBNET \
  --query 'RouteTables[].Routes[].[DestinationCidrBlock,NatGatewayId,GatewayId,State]' --output table
```
✅ Good: `0.0.0.0/0 | nat-xxxx | active`
❌ `blackhole` → route points to a deleted NAT → `terraform apply`
❌ No 0.0.0.0/0 or no output → missing aws_route / association → `terraform apply`

## Step 7: NAT gateway + its public subnet route → IGW
```bash
aws ec2 describe-nat-gateways --region $REGION \
  --query 'NatGateways[?State!=`deleted`].[NatGatewayId,State,SubnetId]' --output table

NAT_SUBNET=<SubnetId-from-above>
aws ec2 describe-route-tables --region $REGION --filters Name=association.subnet-id,Values=$NAT_SUBNET \
  --query 'RouteTables[].Routes[].[DestinationCidrBlock,GatewayId,State]' --output table
```
✅ Good: NAT `available`; NAT subnet has `0.0.0.0/0 | igw-xxxx | active`
❌ Fix: NAT `pending` → wait; no IGW route → public route table association missing → `terraform apply`
(Deleted NATs in the list are old ones: no cost, they disappear by themselves)

## Step 8: Security group + NACL (the guards)
```bash
SG=$(aws ec2 describe-instances --instance-ids $ID --region $REGION \
  --query 'Reservations[].Instances[].SecurityGroups[].GroupId' --output text)
aws ec2 describe-security-groups --group-ids $SG --region $REGION \
  --query 'SecurityGroups[].IpPermissionsEgress[].[IpProtocol,FromPort,ToPort,join(`,`,IpRanges[].CidrIp)]' --output table

aws ec2 describe-network-acls --region $REGION --filters Name=association.subnet-id,Values=$SUBNET \
  --query 'NetworkAcls[].Entries[].[Egress,RuleNumber,Protocol,RuleAction,CidrBlock]' --output table
```
✅ Good: SG egress `443` or `-1` to `0.0.0.0/0` (NAT version needs the internet, not just the VPC CIDR)
✅ Good: NACL rule 100 `allow` 0.0.0.0/0 both directions (default)
❌ Fix: SG egress only to VPC CIDR → change to 0.0.0.0/0; NACL deny → allow 443 out + 1024–65535 in

## Step 9: Everything OK but still not connected? → timing
The agent waits longer after each failed try (backoff). If the network was built AFTER the
instance, it may still be waiting.
```bash
aws ec2 reboot-instances --instance-ids $ID --region $REGION
sleep 180
aws ssm describe-instance-information --region $REGION \
  --query 'InstanceInformationList[].[InstanceId,PingStatus]' --output table
```

## Step 10: Let AWS diagnose it
```bash
aws ssm start-automation-execution --region $REGION \
  --document-name "AWSSupport-TroubleshootManagedInstance" \
  --parameters "InstanceId=$ID"
```
Console: Systems Manager → Automation → open execution → last step Outputs (names the blocker)

## Step 11: Inside the server (once connected)
```bash
systemctl status snap.amazon-ssm-agent.amazon-ssm-agent.service --no-pager   # Ubuntu
systemctl status amazon-ssm-agent --no-pager                                  # Amazon Linux
ps aux | grep [s]sm
curl -sS -o /dev/null -w "%{http_code}\n" https://ssm.ap-southeast-1.amazonaws.com   # any code = reachable
sudo grep -iE "timeout|error|registered|successfully" /var/log/amazon/ssm/amazon-ssm-agent.log | tail -20
```
Log clues: `i/o timeout` = network · `NoCredentialProviders`/`AccessDenied` = IAM · `Successfully registered` = OK

## Error → cause cheat sheet
| Error | Most likely cause | Go to |
|---|---|---|
| `TargetNotConnected` | Agent can't reach SSM, or still waiting after boot | Steps 4–9 |
| `InvalidInstanceId` | Wrong region / wrong instance ID | Step 1–2 |
| `AccessDeniedException` | MY IAM user lacks ssm:StartSession | Step 1 |
| `SessionManagerPlugin is not found` | Plugin not installed / symlink missing | Step 1 |
| `UnsupportedOperation` (console output) | `--latest` on a t2 instance | Step 3 (drop --latest) |

## VPC endpoint version: what changes
- Step 6: private route has only `local` (no NAT); that's correct
- Step 7: replace with: `aws ec2 describe-vpc-endpoints --query 'VpcEndpoints[].[ServiceName,State]'`
  → ssm, ssmmessages, ec2messages all `available`
- Step 8: instance SG egress 443 to **VPC CIDR** is enough; endpoint SG needs **inbound 443** from VPC CIDR
- VPC must have `enable_dns_support` + `enable_dns_hostnames` = true (private DNS)

## Build-order lesson
Network first (IGW → NAT → routes, or endpoints) → instances last.
A full `terraform apply` handles this via dependencies; `-target` builds can leave instances
booting before their road exists → TargetNotConnected until reboot or retry.