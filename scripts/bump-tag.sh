#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
    echo "Usage: $0 <new-tag>"
    echo "Bumps the tag in charts/patientping/values-kind.yaml to <new-tag>"
}
if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
fi

if [[ $# -ne 1 ]]; then
    usage
    exit 2
fi

tag="$1"

if [[ ! "$tag" =~ ^sha-[0-9a-f]{40}$ ]]; then
    echo "bump-tag.sh: TAG must be in the format sha-<40 hex characters>: $tag" >&2
    usage
    exit 2
fi

for repo in patientping-api patientping-web; do
aws ecr describe-images --repository-name "$repo" --region us-east-1 --profile pp-readonly --image-ids imageTag="$tag" > /dev/null || {
    echo "bump-tag.sh: TAG does not exist in ECR: $tag in $repo" >&2
    exit 1
}
done

cd "$(dirname "$0")/.."
charts_file="charts/patientping/values-kind.yaml"
sed -i -E "s|^(\\s+tag: )sha-[0-9a-f]{40}$|\1$tag|" "$charts_file"
grep -q "$tag" "$charts_file" || {
    echo "bump-tag.sh: failed to bump tag in $charts_file to $tag" >&2
    exit 1
}
echo "bump-tag.sh: bumped tag in $charts_file to $tag"
