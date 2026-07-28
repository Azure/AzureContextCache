@description('Short prefix used to name the cache resources. 3-12 lowercase letters/digits, or leave empty to auto-generate.')
@maxLength(12)
param namePrefix string = ''

@description('OPTIONAL. Name of an existing Azure OpenAI account in this resource group to attach the cache-linked deployment to. Leave empty to create a new AOAI account (requires S0 account quota).')
param existingAoaiAccountName string = ''

@description('OPTIONAL. AAD object ID to grant "Cognitive Services OpenAI User" role on the AOAI account. Leave empty to auto-detect the deploying user.')
param principalId string = ''

@description('Principal type for the role assignment. Use ServicePrincipal for a managed identity or service principal.')
@allowed([ 'User', 'ServicePrincipal', 'Group' ])
param principalType string = 'User'

var effectiveNamePrefix = empty(namePrefix) ? 'cc${substring(uniqueString(resourceGroup().id), 0, 10)}' : namePrefix
var createAoai          = empty(existingAoaiAccountName)
var location            = resourceGroup().location
var aoaiAccountName     = createAoai ? '${effectiveNamePrefix}-aoai' : existingAoaiAccountName
var cacheAccountName    = '${effectiveNamePrefix}-cache'
var cacheContainerName  = 'default-container'
var aoaiDeploymentName  = 'context-cache-deployment'
var modelName           = 'gpt-5.4'
var modelVersion        = '2026-03-05-contextcache'
var effectivePrincipalId = empty(principalId) ? deployer().objectId : principalId
var assignRole          = createAoai && !empty(effectivePrincipalId)
var openAiUserRoleId    = '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd'
var tags = {
  sample: 'azure-context-cache-quickstart'
  environment: 'demo'
}

resource aoaiNew 'Microsoft.CognitiveServices/accounts@2024-10-01' = if (createAoai) {
  name: aoaiAccountName
  location: location
  tags: tags
  kind: 'OpenAI'
  sku: { name: 'S0' }
  properties: {
    customSubDomainName: aoaiAccountName
    publicNetworkAccess: 'Enabled'
  }
}

resource aoai 'Microsoft.CognitiveServices/accounts@2024-10-01' existing = {
  name: aoaiAccountName
}

resource cacheAccount 'Microsoft.Storage/contextCaches@2026-01-01-preview' = {
  name: cacheAccountName
  location: location
  tags: tags
  properties: {
    accountKind: 'Regional'
    description: 'Context Cache account (azure-context-cache-quickstart)'
  }
}

resource cacheContainer 'Microsoft.Storage/contextCaches/contextCacheContainers@2026-01-01-preview' = {
  parent: cacheAccount
  name: cacheContainerName
  properties: {
    description: 'Prompt cache container for ${modelName}'
    modelName: modelName
    provider: 'OpenAI'
    timeToLive: 7
  }
}

// The cache-linked deployment MUST go through a nested deployment (module). ARM runs RP
// preflight validation for every resource in a template up-front, before any resource is
// created. The Cognitive Services RP resolves contextCacheContainerId during preflight, so a
// top-level deployment resource fails with 'The context cache container could not be found or
// accessed' even though dependsOn is set.
//
// Nesting alone is NOT enough: if every module parameter is a compile-time constant, ARM expands
// and preflights the nested template together with the parent. Deriving the container ID from a
// runtime reference() forces ARM to defer the nested deployment (and its preflight) until the
// container actually exists. reference(...,'Full').resourceId returns a provider-relative ID, so
// it is prefixed with the resource group ID to form the fully qualified ARM resource ID the RP
// requires.
module aoaiDeployment 'modules/aoai-cache-deployment.bicep' = {
  name: 'aoaiCacheDeployment'
  params: {
    aoaiAccountName: aoaiAccountName
    aoaiDeploymentName: aoaiDeploymentName
    modelName: modelName
    modelVersion: modelVersion
    // Intentional raw reference(): a symbolic .id is a compile-time constant, which would let ARM
    // preflight this module together with the parent and fail before the container exists.
    #disable-next-line use-resource-symbol-reference
    contextCacheContainerId: '${resourceGroup().id}/providers/${reference(cacheContainer.id, '2026-01-01-preview', 'Full').resourceId}'
  }
  dependsOn: [
    aoaiNew
  ]
}

resource openAiUserRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (assignRole) {
  name: guid(aoai.id, effectivePrincipalId, openAiUserRoleId)
  scope: aoai
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', openAiUserRoleId)
    principalId: effectivePrincipalId
    principalType: principalType
  }
  dependsOn: [
    aoaiNew
  ]
}

output azureOpenAIAccountName string  = aoaiAccountName
output azureOpenAIEndpoint string     = createAoai ? aoaiNew.properties.endpoint : aoai.properties.endpoint
output aoaiDeploymentName string      = aoaiDeploymentName
output contextCacheAccountName string = cacheAccount.name
output contextCacheContainerId string = cacheContainer.id
output modelName string               = modelName
output modelVersion string            = modelVersion
output openAIUserPrincipalId string   = assignRole ? effectivePrincipalId : ''
