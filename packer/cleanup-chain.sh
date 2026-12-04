#!/usr/bin/env bash
# Delete everything test-chain.sh created (instances, DNS zone, security group). AMIs are kept.
set -uo pipefail
export AWS_REGION="${AWS_REGION:-ap-southeast-1}"
STATE=".fake-chain.env"
[[ -f "$STATE" ]] || { echo "No $STATE found - nothing to clean."; exit 0; }
source "$STATE"

if [[ -n "${IDS:-}" ]]; then
  echo "== Terminating instances: $IDS"
  aws ec2 terminate-instances --instance-ids $IDS >/dev/null
  aws ec2 wait instance-terminated --instance-ids $IDS
fi

if [[ -n "${ZONE:-}" ]]; then
  echo "== Deleting DNS records and zone $ZONE"
  for pair in "account:${PRIV_ACCOUNT:-}" "statement:${PRIV_STATEMENT:-}"; do
    name=${pair%%:*}; addr=${pair#*:}
    [[ -n "$addr" ]] && aws route53 change-resource-record-sets --hosted-zone-id "$ZONE" --change-batch \
      "{\"Changes\":[{\"Action\":\"DELETE\",\"ResourceRecordSet\":{\"Name\":\"$name.$DOMAIN\",\"Type\":\"A\",\"TTL\":60,\"ResourceRecords\":[{\"Value\":\"$addr\"}]}}]}" >/dev/null
  done
  aws route53 delete-hosted-zone --id "$ZONE" >/dev/null
fi

if [[ -n "${SG:-}" ]]; then
  echo "== Deleting security group $SG"
  aws ec2 delete-security-group --group-id "$SG"
fi

rm -f "$STATE"
echo "Done. Your 3 AMIs are untouched."
