@description('Name of the Azure OpenAI (Cognitive Services) account that hosts the deployment.')
param aoaiAccountName string

@description('Name of the model deployment to create on the AOAI account.')
param aoaiDeploymentName string

@description('Model name to deploy.')
param modelName string

@description('Model version to deploy.')
param modelVersion string

@description('Resource ID of the context cache container to link the deployment to.')
param contextCacheContainerId string

@description('Deployment SKU name.')
param skuName string = 'Standard'

@description('Deployment SKU capacity.')
param skuCapacity int = 100

resource aoai 'Microsoft.CognitiveServices/accounts@2024-10-01' existing = {
  name: aoaiAccountName
}

resource aoaiDeployment 'Microsoft.CognitiveServices/accounts/deployments@2026-03-15-preview' = {
  parent: aoai
  name: aoaiDeploymentName
  sku: {
    name: skuName
    capacity: skuCapacity
  }
  properties: {
    model: {
      format: 'OpenAI'
      name: modelName
      version: modelVersion
    }
    contextCacheContainerId: contextCacheContainerId
  }
}

output deploymentName string = aoaiDeployment.name
