#!/usr/bin/env bash
# Print the demo role's CreateKey and ScheduleKeyDeletion events from CloudTrail
# Event history, showing who each one is attributed to.
#
# Usage: ./cloudtrail-before-after.sh [role-name] [region] [hours-back]
# Needs: aws CLI v2, jq, and cloudtrail:LookupEvents.
# CloudTrail usually delivers events within 5-15 minutes of the API call.
set -euo pipefail

ROLE_NAME="${1:-attribution-demo}"
REGION="${2:-us-east-1}"
HOURS="${3:-24}"

if date -u -d "1 hour ago" >/dev/null 2>&1; then
  START="$(date -u -d "${HOURS} hours ago" +%Y-%m-%dT%H:%M:%SZ)"   # GNU date
else
  START="$(date -u -v-"${HOURS}"H +%Y-%m-%dT%H:%M:%SZ)"            # BSD/macOS date
fi

{
  printf 'TIME\tEVENT\tSESSION_NAME\tSOURCE_IDENTITY\tUSER_AGENT\n'
  for EVENT in CreateKey ScheduleKeyDeletion; do
    aws cloudtrail lookup-events \
      --region "$REGION" \
      --lookup-attributes "AttributeKey=EventName,AttributeValue=${EVENT}" \
      --start-time "$START" \
      --query 'Events[].CloudTrailEvent' --output json \
    | jq -r --arg role "$ROLE_NAME" '
        .[] | fromjson
        | select(.userIdentity.type == "AssumedRole")
        | select(.userIdentity.sessionContext.sessionIssuer.userName == $role)
        | [ .eventTime,
            .eventName,
            (.userIdentity.arn | split("/") | last),
            (.userIdentity.sessionContext.sourceIdentity // "-"),
            ((.userAgent // "-") | .[0:60])
          ] | @tsv'
  done | sort
} | column -t -s $'\t'
