#!/usr/bin/env bash
# Launch customer -> account -> statement from your 3 Packer AMIs and test the chain.
# Run from your Mac:  bash test-chain.sh
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-southeast-1}"
OWNER="${OWNER:-htoo}"
DOMAIN="${DOMAIN:-fake.internal}"
TYPE="${TYPE:-t3.micro}"
STATE=".fake-chain.env"      # IDs saved here so cleanup-chain.sh can delete them

echo "== 1. Find the newest AMI for each service"
ami() {
  aws ec2 describe-images --owners self \
    --filters "Name=tag:Name,Values=${OWNER}-fake-$1" \
    --query 'sort_by(Images,&CreationDate)[-1].ImageId' --output text
}
AMI_CUSTOMER=$(ami customer); AMI_ACCOUNT=$(ami account); AMI_STATEMENT=$(ami statement)
echo "customer=$AMI_CUSTOMER  account=$AMI_ACCOUNT  statement=$AMI_STATEMENT"
for a in "$AMI_CUSTOMER" "$AMI_ACCOUNT" "$AMI_STATEMENT"; do
  [[ "$a" == ami-* ]] || { echo "Missing AMI. Did packer build finish?"; exit 1; }
done

echo "== 2. Default VPC + security group"
VPC=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[0].VpcId' --output text)
MYIP=$(curl -s https://checkip.amazonaws.com)
SG=$(aws ec2 create-security-group --group-name fake-chain-sg --description "fake-service chain test" \
       --vpc-id "$VPC" --query GroupId --output text)
echo "SG=$SG" > "$STATE"
# instances in this SG can call each other on 9090
aws ec2 authorize-security-group-ingress --group-id "$SG" --protocol tcp --port 9090 --source-group "$SG" >/dev/null
# you can call them from your Mac on 9090
aws ec2 authorize-security-group-ingress --group-id "$SG" --protocol tcp --port 9090 --cidr "${MYIP}/32" >/dev/null
echo "VPC=$VPC  SG=$SG  your IP=$MYIP"

echo "== 3. Launch 3 instances"
launch() {
  aws ec2 run-instances --image-id "$2" --instance-type "$TYPE" --security-group-ids "$SG" \
    --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=${OWNER}-fake-$1}]" \
    --query 'Instances[0].InstanceId' --output text
}
ID_CUSTOMER=$(launch customer "$AMI_CUSTOMER")
ID_ACCOUNT=$(launch account "$AMI_ACCOUNT")
ID_STATEMENT=$(launch statement "$AMI_STATEMENT")
echo "IDS=\"$ID_CUSTOMER $ID_ACCOUNT $ID_STATEMENT\"" >> "$STATE"
aws ec2 wait instance-running --instance-ids $ID_CUSTOMER $ID_ACCOUNT $ID_STATEMENT

ip() { aws ec2 describe-instances --instance-ids "$1" --query "Reservations[0].Instances[0].$2" --output text; }
PRIV_ACCOUNT=$(ip "$ID_ACCOUNT" PrivateIpAddress)
PRIV_STATEMENT=$(ip "$ID_STATEMENT" PrivateIpAddress)
PUB_CUSTOMER=$(ip "$ID_CUSTOMER" PublicIpAddress)
echo "customer public=$PUB_CUSTOMER  account private=$PRIV_ACCOUNT  statement private=$PRIV_STATEMENT"

echo "== 4. Private DNS zone $DOMAIN (so account.$DOMAIN / statement.$DOMAIN resolve)"
ZONE=$(aws route53 create-hosted-zone --name "$DOMAIN" --caller-reference "fake-$(date +%s)" \
         --vpc "VPCRegion=$AWS_REGION,VPCId=$VPC" --hosted-zone-config PrivateZone=true \
         --query 'HostedZone.Id' --output text)
echo "ZONE=$ZONE" >> "$STATE"
echo "PRIV_ACCOUNT=$PRIV_ACCOUNT" >> "$STATE"
echo "PRIV_STATEMENT=$PRIV_STATEMENT" >> "$STATE"
echo "DOMAIN=$DOMAIN" >> "$STATE"

record() {  # $1=action $2=name $3=ip
  aws route53 change-resource-record-sets --hosted-zone-id "$ZONE" --change-batch \
    "{\"Changes\":[{\"Action\":\"$1\",\"ResourceRecordSet\":{\"Name\":\"$2.$DOMAIN\",\"Type\":\"A\",\"TTL\":60,\"ResourceRecords\":[{\"Value\":\"$3\"}]}}]}" >/dev/null
}
record CREATE account   "$PRIV_ACCOUNT"
record CREATE statement "$PRIV_STATEMENT"

echo "== 5. Wait for services to boot, then call customer"
for i in $(seq 1 30); do
  if curl -s --max-time 3 "http://$PUB_CUSTOMER:9090/health" >/dev/null; then break; fi
  sleep 5
done
curl -s "http://$PUB_CUSTOMER:9090"
echo
echo "Browser UI:  http://$PUB_CUSTOMER:9090/ui/"
echo "When done:   bash cleanup-chain.sh"
