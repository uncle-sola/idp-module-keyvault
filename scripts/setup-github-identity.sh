#!/usr/bin/env bash
# Set up what this repo's apply tests need in Azure and GitHub. Run it once, as someone who can
# create app registrations and assign roles (Owner or User Access Administrator), with az and gh
# signed in. It is safe to re-run: anything that already exists is left as it is.
#
#   ./scripts/setup-github-identity.sh
#
# It creates:
#   - the module test resource group (shared by every idp-module-* repo);
#   - the idp-module-keyvault-github app registration, with a federated credential for this repo's
#     module-test environment and no client secret;
#   - its roles, on the test resource group only: Contributor, and Role Based Access Control
#     Administrator limited to the Key Vault data roles the module allows;
#   - the module-test GitHub environment and its variables (IDs, not secrets).
#
# Run it again if the test resource group is deleted: deleting it deletes the role assignments.
set -euo pipefail

REPO="${REPO:-uncle-sola/idp-module-keyvault}"
APP_NAME="${APP_NAME:-idp-module-keyvault-github}"
GITHUB_ENVIRONMENT="${GITHUB_ENVIRONMENT:-module-test}"
RESOURCE_GROUP="${RESOURCE_GROUP:-dev-idp-uks-rg-moduletest}"
LOCATION="${LOCATION:-uksouth}"

SUBSCRIPTION_ID="$(az account show --query id --output tsv)"
TENANT_ID="$(az account show --query tenantId --output tsv)"
SCOPE="/subscriptions/$SUBSCRIPTION_ID/resourceGroups/$RESOURCE_GROUP"
echo "Repo: $REPO  Identity: $APP_NAME  Subscription: $(az account show --query name --output tsv)" >&2

if [ "$(az group exists --name "$RESOURCE_GROUP")" = "true" ]; then
  echo "exists  resource group $RESOURCE_GROUP" >&2
else
  az group create --name "$RESOURCE_GROUP" --location "$LOCATION" --tags purpose=module-test --output none
  echo "added   resource group $RESOURCE_GROUP" >&2
fi

CLIENT_ID="$(az ad app list --display-name "$APP_NAME" --query "[0].appId" --output tsv)"
if [ -z "$CLIENT_ID" ]; then
  CLIENT_ID="$(az ad app create --display-name "$APP_NAME" --sign-in-audience AzureADMyOrg --query appId --output tsv)"
  echo "added   app registration $APP_NAME ($CLIENT_ID)" >&2
else
  echo "exists  app registration $APP_NAME ($CLIENT_ID)" >&2
fi

PRINCIPAL_ID="$(az ad sp list --filter "appId eq '$CLIENT_ID'" --query "[0].id" --output tsv)"
if [ -z "$PRINCIPAL_ID" ]; then
  PRINCIPAL_ID="$(az ad sp create --id "$CLIENT_ID" --query id --output tsv)"
  echo "added   service principal $PRINCIPAL_ID" >&2
fi

# GitHub puts the owner's and repo's permanent IDs in the subject. The plain owner/repo form is refused
read -r OWNER_ID REPO_ID <<<"$(gh api "repos/$REPO" --jq '"\(.owner.id) \(.id)"')"
SUBJECT="repo:${REPO%%/*}@${OWNER_ID}/${REPO##*/}@${REPO_ID}:environment:${GITHUB_ENVIRONMENT}"
if [ -n "$(az ad app federated-credential list --id "$CLIENT_ID" --query "[?subject=='$SUBJECT'].id" --output tsv)" ]; then
  echo "exists  federated credential for $SUBJECT" >&2
else
  az ad app federated-credential create --id "$CLIENT_ID" --output none --parameters "$(
    jq -n --arg name "github-${REPO##*/}-${GITHUB_ENVIRONMENT}" --arg subject "$SUBJECT" \
      '{name: $name, issuer: "https://token.actions.githubusercontent.com", subject: $subject, audiences: ["api://AzureADTokenExchange"]}'
  )"
  echo "added   federated credential for $SUBJECT" >&2
fi

assign() { # role, then any extra arguments for az role assignment create
  local role="$1"
  shift
  if [ -n "$(az role assignment list --assignee "$PRINCIPAL_ID" --role "$role" --scope "$SCOPE" --query "[0].id" --output tsv 2>/dev/null)" ]; then
    echo "exists  $role on $RESOURCE_GROUP" >&2
    return
  fi
  # A new service principal can take a minute to reach every part of Entra ID
  local attempt
  for attempt in 1 2 3 4 5 6; do
    if az role assignment create --assignee-object-id "$PRINCIPAL_ID" --assignee-principal-type ServicePrincipal \
      --role "$role" --scope "$SCOPE" --output none "$@"; then
      echo "added   $role on $RESOURCE_GROUP" >&2
      return
    fi
    echo "waiting to retry $role (attempt $attempt)" >&2
    sleep 15
  done
  echo "FAILED  $role on $RESOURCE_GROUP" >&2
  exit 1
}

# The data roles the module allows (see role_assignments in variables.tf)
ROLE_IDS=()
for role in "Key Vault Reader" "Key Vault Secrets User" "Key Vault Secrets Officer" \
  "Key Vault Crypto User" "Key Vault Crypto Officer" "Key Vault Certificates Officer"; do
  ROLE_IDS+=("$(az role definition list --name "$role" --query "[0].name" --output tsv)")
done
ROLE_LIST="$(IFS=,; echo "${ROLE_IDS[*]}")"
CONDITION="((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$ROLE_LIST})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$ROLE_LIST}))"

assign "Contributor"
assign "Role Based Access Control Administrator" --condition "$CONDITION" --condition-version "2.0"

gh api --method PUT "repos/$REPO/environments/$GITHUB_ENVIRONMENT" --silent
gh variable set AZURE_CLIENT_ID --repo "$REPO" --env "$GITHUB_ENVIRONMENT" --body "$CLIENT_ID"
gh variable set AZURE_TENANT_ID --repo "$REPO" --env "$GITHUB_ENVIRONMENT" --body "$TENANT_ID"
gh variable set AZURE_SUBSCRIPTION_ID --repo "$REPO" --env "$GITHUB_ENVIRONMENT" --body "$SUBSCRIPTION_ID"
gh variable set MODULE_TEST_RESOURCE_GROUP --repo "$REPO" --env "$GITHUB_ENVIRONMENT" --body "$RESOURCE_GROUP"
echo "GitHub environment $GITHUB_ENVIRONMENT is ready. New roles can take about 5 minutes to work." >&2
